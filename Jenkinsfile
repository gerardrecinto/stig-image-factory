pipeline {
  agent { label 'kvm' }
  options {
    timestamps()
    timeout(time: 90, unit: 'MINUTES')
    disableConcurrentBuilds()
  }
  triggers { cron('H 6 * * 1') }
  stages {
    stage('Unit tests') { steps { sh 'make test' } }
    stage('Build and harden') { steps { sh 'make image' } }
    stage('STIG gate') { steps { sh 'make gate' } }
  }
  post {
    always { archiveArtifacts artifacts: 'out/*.xml, out/*.html, out/*.log, out/summary.json, out/SHA256SUMS', allowEmptyArchive: true }
    success { archiveArtifacts artifacts: 'out/*.qcow2, out/*.vmdk' }
  }
}
