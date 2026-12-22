pipeline {
  agent any
  options {
    disableConcurrentBuilds()
    skipDefaultCheckout()
    timestamps()
    timeout(time: 90, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '10'))
  }
  triggers { githubPush() }
  parameters {
    string(name: 'CLEANUP_DELAY_MINUTES', defaultValue: '20', description: 'Wait before everything is removed')
  }
  environment {
    TAG = "1.${BUILD_NUMBER}.0"
    NEXT_TAG = "1.${BUILD_NUMBER}.1"   // second version, for the rolling update
  }
  stages {
    stage('Code Fetch') {
      steps {
        checkout scm
        sh '''
          echo "Repository: $(git config --get remote.origin.url)"
          echo "Branch:     ${GIT_BRANCH:-main}"
          echo "Commit:     $(git log -1 --format='%h %s (%an)')"
          git status --short --branch
          echo "Checkout OK"
          rm -rf evidence reports; mkdir -p evidence reports
        '''
      }
    }
    stage('Build') {
      agent { docker { image 'python:3.12-slim'; reuseNode true; args '-e HOME=/tmp' } }
      steps {
        sh '''
          set -e
          for s in products orders web; do
            echo "== Building $s =="
            python -m venv --clear services/$s/.venv
            services/$s/.venv/bin/pip install -q --no-cache-dir -r services/$s/requirements-dev.txt
            services/$s/.venv/bin/python -m py_compile services/$s/app.py
            services/$s/.venv/bin/pip check
          done
        '''
      }
    }
    stage('Unit Tests') {
      agent { docker { image 'python:3.12-slim'; reuseNode true; args '-e HOME=/tmp' } }
      steps {
        sh '''
          rc=0
          for s in products orders web; do
            (cd services/$s && .venv/bin/python -m pytest -v --junitxml=../../reports/unit-$s.xml) || rc=1
          done
          exit $rc
        '''
      }
      post { always { junit 'reports/unit-*.xml' } }
    }
    stage('Docker Images') {
      steps {
        script {
          docker.withRegistry('', 'dockerhub') {
            withCredentials([usernamePassword(credentialsId: 'dockerhub', usernameVariable: 'DH_USER', passwordVariable: 'DH_UNUSED')]) {
              env.REGISTRY_USER = env.DH_USER
            }
            for (s in ['products', 'orders', 'web']) {
              def image = docker.build("${env.REGISTRY_USER}/shop-${s}:${env.TAG}", "--build-arg APP_VERSION=${env.TAG} services/${s}")
              image.push()
              image.push('latest')
            }
            docker.build("${env.REGISTRY_USER}/shop-web:${env.NEXT_TAG}", "--build-arg APP_VERSION=${env.NEXT_TAG} services/web").push()
          }
        }
        sh 'docker images | grep "/shop-" | tee evidence/images.txt'
      }
    }
    stage('Functional Tests') {
      steps {
        sh '''
          set -e
          export DB_PASSWORD=$(openssl rand -hex 16)
          docker compose -p shop-test -f docker-compose.test.yml up -d
          docker run --rm --network shop-test_default -u $(id -u):$(id -g) -e HOME=/tmp -v "$PWD:/w" -w /w python:3.12-slim sh -c '
            python -m venv /tmp/v && /tmp/v/bin/pip install -q --no-cache-dir -r functional-tests/requirements.txt &&
            /tmp/v/bin/pytest -v -p no:cacheprovider functional-tests --junitxml=reports/functional.xml --html=reports/functional.html --self-contained-html'
        '''
      }
      post {
        always {
          sh 'DB_PASSWORD=x docker compose -p shop-test -f docker-compose.test.yml down -v'
          junit 'reports/functional.xml'
          publishHTML(target: [reportDir: 'reports', reportFiles: 'functional.html', reportName: 'Functional Test Report',
                               keepAll: true, alwaysLinkToLastBuild: true, allowMissing: false])
          archiveArtifacts artifacts: 'reports/screenshots/*.png', allowEmptyArchive: true
        }
      }
    }
    stage('Kubernetes Deployment') {
      steps {
        sh '''
          set -e
          minikube status || minikube start --driver=docker --cpus=2 --memory=4g
          bash scripts/deploy.sh "$REGISTRY_USER" "$TAG" | tee evidence/deploy.txt
        '''
      }
    }
    stage('Prometheus and Grafana') {
      steps { sh 'bash -o pipefail -c "bash scripts/monitoring.sh | tee evidence/monitoring.txt"' }
    }
    stage('Recovery and Rolling Update') {
      steps { sh 'bash scripts/resilience.sh "$REGISTRY_USER" "$NEXT_TAG"' }
    }
    stage('Load Test and Autoscaling') {
      steps { sh 'bash scripts/load-test.sh' }
    }
    stage('Capture Evidence') {
      steps {
        sh '''
          set -e
          docker rm -f shop-shots 2>/dev/null || true
          docker run -d --name shop-shots --network minikube --network-alias shots --shm-size 1g selenium/standalone-chrome:131.0
          docker run --rm --network minikube -u $(id -u):$(id -g) -e HOME=/tmp -e CLUSTER_IP=$(minikube ip) -v "$PWD:/w" -w /w python:3.12-slim sh -c '
            python -m venv /tmp/v && /tmp/v/bin/pip install -q --no-cache-dir selenium==4.27.1 && /tmp/v/bin/python scripts/screenshots.py'
        '''
      }
      post { always { sh 'docker rm -f shop-shots || true' } }
    }
  }
  post {
    always {
      archiveArtifacts artifacts: 'evidence/**', allowEmptyArchive: true
      script {
        if (env.REGISTRY_USER) {
          echo "Cleaning up in ${params.CLEANUP_DELAY_MINUTES ?: '20'} minutes"
          sleep time: (params.CLEANUP_DELAY_MINUTES ?: '20').toInteger(), unit: 'MINUTES'
          sh 'mkdir -p evidence; bash scripts/cleanup.sh "$REGISTRY_USER" 2>&1 | tee evidence/cleanup.txt'
          archiveArtifacts artifacts: 'evidence/cleanup.txt', allowEmptyArchive: true
        }
      }
    }
  }
}
