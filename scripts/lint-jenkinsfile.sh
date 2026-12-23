#!/usr/bin/env bash
# Start a throwaway Jenkins and ask its declarative linter to check the Jenkinsfile. Needs docker.
set -euo pipefail
cd "$(dirname "$0")/.."
docker run -d --name jflint -p 127.0.0.1:8089:8080 -e JAVA_OPTS=-Djenkins.install.runSetupWizard=false --user root --entrypoint bash jenkins/jenkins:lts-jdk21 \
  -c 'jenkins-plugin-cli --plugins pipeline-model-definition && cp -r /usr/share/jenkins/ref/plugins /var/jenkins_home/ && exec /usr/local/bin/jenkins.sh' >/dev/null
trap 'docker rm -f jflint >/dev/null' EXIT
for _ in $(seq 60); do curl -fsS -o /dev/null http://127.0.0.1:8089/api/json 2>/dev/null && break; sleep 5; done
out=$(curl -fsS -X POST -F "jenkinsfile=<Jenkinsfile" http://127.0.0.1:8089/pipeline-model-converter/validate)
echo "$out"
grep -q "successfully validated" <<<"$out"
