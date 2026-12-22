#!/usr/bin/env bash
# Prepares a fresh Ubuntu 24.04 server: Docker, Jenkins, kubectl, Minikube.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
[ "$(id -u)" = 0 ] || { echo "Run with sudo"; exit 1; }
REPO_URL="${1:?Usage: setup-server.sh <repo url>}"

if ! swapon --show | grep -q .; then
  fallocate -l 4G /swapfile; chmod 600 /swapfile; mkswap /swapfile; swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
apt-get update -q
apt-get install -yq docker.io docker-compose-v2 docker-buildx openjdk-21-jre-headless fontconfig git curl
install -d /etc/apt/keyrings
curl -fsSL https://pkg.jenkins.io/debian-stable/jenkins.io-2026.key -o /etc/apt/keyrings/jenkins.asc
echo "deb [signed-by=/etc/apt/keyrings/jenkins.asc] https://pkg.jenkins.io/debian-stable binary/" > /etc/apt/sources.list.d/jenkins.list
apt-get update -q
apt-get install -yq jenkins
usermod -aG docker jenkins

K=$(curl -fsSL https://dl.k8s.io/release/stable.txt)
curl -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/$K/bin/linux/amd64/kubectl"
echo "$(curl -fsSL "https://dl.k8s.io/release/$K/bin/linux/amd64/kubectl.sha256")  /usr/local/bin/kubectl" | sha256sum -c
curl -fsSLo /usr/local/bin/minikube https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
echo "$(curl -fsSL https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64.sha256 | cut -d' ' -f1)  /usr/local/bin/minikube" | sha256sum -c
chmod 755 /usr/local/bin/kubectl /usr/local/bin/minikube

# Plugins, then the pipeline job. Jenkins stays locked until add-credentials.sh is run.
P=$(curl -fsSL https://api.github.com/repos/jenkinsci/plugin-installation-manager-tool/releases/latest |
    python3 -c "import json,sys;print(next(a['browser_download_url'] for a in json.load(sys.stdin)['assets'] if a['name'].endswith('.jar')))")
curl -fsSLo /opt/jenkins-plugin-manager.jar "$P"
install -d -o jenkins -g jenkins /var/lib/jenkins/plugins /var/lib/jenkins/init.groovy.d
systemctl stop jenkins
sudo -u jenkins java -jar /opt/jenkins-plugin-manager.jar --war /usr/share/java/jenkins.war -d /var/lib/jenkins/plugins \
  --plugins git github workflow-aggregator docker-workflow junit htmlpublisher credentials-binding plain-credentials pipeline-stage-view timestamper
cat > /var/lib/jenkins/init.groovy.d/20-job.groovy <<G
import jenkins.model.Jenkins
import org.jenkinsci.plugins.workflow.job.WorkflowJob
import org.jenkinsci.plugins.workflow.cps.CpsScmFlowDefinition
import hudson.plugins.git.*
import com.cloudbees.jenkins.GitHubPushTrigger
def j = Jenkins.instance
if (j.getItem('shop-pipeline') == null) {
  def job = j.createProject(WorkflowJob, 'shop-pipeline')
  def scm = new GitSCM(GitSCM.createRepoList('$REPO_URL', null), [new BranchSpec('*/main')], null, null, [])
  job.definition = new CpsScmFlowDefinition(scm, 'Jenkinsfile')
  job.addProperty(new com.coravy.hudson.plugins.github.GithubProjectProperty('${REPO_URL%.git}'))
  def t = new GitHubPushTrigger(); job.addTrigger(t); t.start(job, true)
  job.save()
}
G
chown -R jenkins:jenkins /var/lib/jenkins/init.groovy.d
systemctl enable --now jenkins
sudo -u jenkins -H minikube start --driver=docker --cpus=2 --memory=4g
sudo -u jenkins -H minikube addons enable metrics-server
sudo -u jenkins -H kubectl get nodes
echo "SERVER SETUP COMPLETE"
