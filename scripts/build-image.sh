#!/usr/bin/env bash
# Boot AlmaLinux 9 in QEMU, scan it, harden it, reboot, scan again, export the image.
# Needs Linux x86_64 with /dev/kvm, qemu-system-x86_64, qemu-img and genisoimage.
set -euo pipefail
cd "$(dirname "$0")/.."

BASE_URL=${BASE_URL:-https://repo.almalinux.org/almalinux/9/cloud/x86_64/images}
IMAGE=AlmaLinux-9-GenericCloud-latest.x86_64.qcow2
OUT=${OUT:-out}
PORT=${PORT:-2222}

for tool in qemu-system-x86_64 qemu-img genisoimage ssh curl sha256sum python3; do
  command -v "$tool" >/dev/null || { echo "missing $tool. On Ubuntu: sudo apt-get install qemu-system-x86 qemu-utils genisoimage"; exit 1; }
done
[ -w /dev/kvm ] || { echo "/dev/kvm is not writable. Run on a Linux host with KVM, or try 'make demo' which needs no VM."; exit 1; }

mkdir -p "$OUT/work"
cd "$OUT/work"

echo "== download and verify base image"
curl -fsSLO "$BASE_URL/CHECKSUM"
[ -f "$IMAGE" ] || curl -fSL --retry 3 -o "$IMAGE" "$BASE_URL/$IMAGE"
grep -E "[ *]$IMAGE\$" CHECKSUM | sha256sum -c -

qemu-img create -q -f qcow2 -F qcow2 -b "$IMAGE" disk.qcow2 20G

# ECDSA because ed25519 is rejected once the guest runs the FIPS crypto policy.
rm -f id_ecdsa id_ecdsa.pub
ssh-keygen -q -t ecdsa -b 384 -N '' -f id_ecdsa
cat > user-data <<CLOUD
#cloud-config
users:
  - name: builder
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: true
    ssh_authorized_keys: ["$(cat id_ecdsa.pub)"]
CLOUD
printf 'instance-id: stig-build\nlocal-hostname: stig-build\n' > meta-data
genisoimage -quiet -output seed.iso -volid cidata -joliet -rock user-data meta-data

echo "== boot"
qemu-system-x86_64 -enable-kvm -cpu host -smp 2 -m 4096 -display none \
  -drive file=disk.qcow2,if=virtio -drive file=seed.iso,if=virtio,format=raw \
  -nic "user,model=virtio,hostfwd=tcp:127.0.0.1:$PORT-:22" \
  -serial file:console.log -pidfile qemu.pid -daemonize
trap '[ -f qemu.pid ] && kill "$(cat qemu.pid)" 2>/dev/null || true' EXIT

SSH_OPTS=(-i id_ecdsa -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 -o ServerAliveInterval=30)
guest() { ssh "${SSH_OPTS[@]}" -p "$PORT" builder@127.0.0.1 "$@"; }
push() { scp "${SSH_OPTS[@]}" -q -P "$PORT" -r "$1" "builder@127.0.0.1:$2"; }
pull() { scp "${SSH_OPTS[@]}" -q -P "$PORT" "builder@127.0.0.1:$1" "$2"; }
wait_ssh() {
  for _ in $(seq 90); do guest true 2>/dev/null && return 0; sleep 5; done
  echo "guest never answered on ssh. Last console lines:"; tail -40 console.log; return 1
}
scan() {
  # oscap exits 2 when rules fail, which is expected before hardening.
  guest "sudo oscap xccdf eval --profile stig --results /tmp/$1.xml --report /tmp/$1.html /usr/share/xml/scap/ssg/content/ssg-almalinux9-ds.xml >/dev/null; rc=\$?; sudo chmod 644 /tmp/$1.xml /tmp/$1.html; [ \$rc -eq 0 ] || [ \$rc -eq 2 ]"
  pull "/tmp/$1.xml" "../$1.xml"
  pull "/tmp/$1.html" "../$1.html"
}

wait_ssh
guest "sudo cloud-init status --wait >/dev/null || true"
guest "sudo dnf -y -q install scap-security-guide openscap-scanner ansible-core initscripts-service >/dev/null && sudo ansible-galaxy collection install -p /usr/share/ansible/collections community.general ansible.posix >/dev/null"

echo "== baseline scan"
scan baseline

echo "== harden"
SKIP=$(python3 ../../tools/gate.py skip-tags --waivers ../../waivers.json)
push ../../ansible /tmp/ansible
guest "sudo ansible-playbook -i localhost, -c local /usr/share/scap-security-guide/ansible/almalinux9-playbook-stig.yml --skip-tags '$SKIP'" > ../ssg-ansible.log || echo "SSG playbook reported failed tasks, see out/ssg-ansible.log. The rescan decides."
guest "sudo ansible-playbook -i localhost, -c local /tmp/ansible/site.yml"

echo "== reboot and rescan"
guest "sudo systemctl reboot" || true
sleep 20
wait_ssh
scan hardened

echo "== export image"
# One sudo call: once the build account is gone, a second sudo would fail.
guest "sudo sh -c 'cloud-init clean --logs; rm -f /etc/ssh/ssh_host_* /etc/sudoers.d/90-cloud-init-users; userdel -rf builder; systemctl poweroff'" || true
alive() { [ -f qemu.pid ] && kill -0 "$(cat qemu.pid)" 2>/dev/null; }
for _ in $(seq 150); do alive || break; sleep 2; done
if alive; then echo "guest did not power off, refusing to export a running disk"; exit 1; fi
qemu-img convert -c -O qcow2 disk.qcow2 ../stig-almalinux9.qcow2
qemu-img convert -O vmdk -o subformat=streamOptimized disk.qcow2 ../stig-almalinux9.vmdk
(cd .. && sha256sum stig-almalinux9.qcow2 stig-almalinux9.vmdk > SHA256SUMS)
echo "== done: $OUT/stig-almalinux9.qcow2"
