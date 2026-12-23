# stig-image-factory

Build a hardened AlmaLinux 9 (RHEL compatible) VM image and keep the scan that proves it.

**[Live report](https://gerardrecinto.github.io/stig-image-factory/)**

[![build](https://github.com/gerardrecinto/stig-image-factory/actions/workflows/build.yml/badge.svg)](https://github.com/gerardrecinto/stig-image-factory/actions/workflows/build.yml)

It boots the official cloud image in QEMU/KVM, scans it with OpenSCAP, applies the DISA STIG profile with Ansible, reboots, scans again, and exports QCOW2 and VMDK. A high severity failure without a dated waiver fails the build.

Recorded run on a GitHub Actions runner, 2026-12-22:

| | Rules passing |
|---|---|
| Stock cloud image | 162 of 424 (38.2%) |
| After hardening and reboot | 412 of 428 (96.3%) |

No high severity rule is left failing. The 16 that still fail are listed on the live report.

## Try it in a minute

Needs `git`, `make` and `python3`. No VM.

```bash
git clone https://github.com/gerardrecinto/stig-image-factory
cd stig-image-factory
make demo
```

This re-runs the gate on the recorded scan results in `docs/data/`.

## Build the image

Needs Linux x86_64 with KVM. A run takes around 20 to 30 minutes on a GitHub Actions runner.

```bash
sudo apt-get install -y make qemu-system-x86 qemu-utils genisoimage openssh-client curl
make image gate
```

| Output in `out/` | What it is |
|---|---|
| `stig-almalinux9.qcow2`, `.vmdk`, `SHA256SUMS` | The hardened image |
| `baseline.html`, `hardened.html` | Full OpenSCAP reports |
| `summary.json` | Per rule before and after, with 800-53 references |
| `ssg-ansible.log`, `work/console.log` | Start here when a build fails |

If `make image` stops with `/dev/kvm is not writable`, run `sudo usermod -aG kvm $USER` and log in again.

## Waivers

`waivers.json` is the only place a rule gets excused. Each entry needs a reason and an expiry date. Active waivers are skipped by Ansible and allowed by the gate. An expired waiver fails the build until someone looks at it again.

## vSphere and Jenkins

`terraform/vsphere` clones a VM from a template made from the VMDK. Upload it first (for example with `govc import.vmdk`), mark it as a template, then:

```bash
export VSPHERE_SERVER=... VSPHERE_USER=... VSPHERE_PASSWORD=...
terraform -chdir=terraform/vsphere init
terraform -chdir=terraform/vsphere apply
```

`Jenkinsfile` runs the same make targets on an agent labeled `kvm`. CI checks it with the linter of a real Jenkins controller.

## Limits

- The exported image is not booted again after export.
- This is a lab, not an accreditation.
- AlmaLinux is not RHEL. The STIG profile comes from scap-security-guide.
- The vSphere module passes `terraform validate` but has not been applied to an ESXi host. The Jenkinsfile is linted, not run on a Jenkins agent.
- The image has one root partition, so the separate partition rules fail.
- FIPS mode is turned on. Ed25519 SSH keys stop working: use ECDSA or RSA.
- The GRUB password is random and thrown away. Set your own before you need to edit boot entries.
