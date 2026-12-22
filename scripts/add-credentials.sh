#!/usr/bin/env bash
# Run this yourself on the server. It asks for your DockerHub token and a new
# Jenkins password, stores them in Jenkins, and never prints or keeps them.
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
read -rp  "DockerHub username: " DH_USER
read -rsp "Paste DockerHub token (hidden): " DH_TOKEN; echo
read -rsp "Choose a Jenkins password for user 'admin' (hidden): " JPW; echo
read -rsp "Repeat the Jenkins password: " JPW2; echo
DH_USER=$(printf %s "$DH_USER" | tr -d '[:space:]'); DH_TOKEN=$(printf %s "$DH_TOKEN" | tr -d '[:space:]')
[ "$JPW" = "$JPW2" ] || { echo "Passwords differ. Nothing was changed."; exit 1; }
[ ${#JPW} -ge 10 ] || { echo "Use at least 10 characters. Nothing was changed."; exit 1; }
[ -n "$DH_USER" ] && [ -n "$DH_TOKEN" ] || { echo "Username and token are required."; exit 1; }
J=/var/lib/jenkins; S=$J/.setup-secrets
trap 'rm -f "$S" "$J/init.groovy.d/10-credentials.groovy"' EXIT
install -m 600 -o jenkins -g jenkins /dev/null "$S"
for v in "$DH_USER" "$DH_TOKEN" "$JPW"; do printf %s "$v" | base64 -w0; echo; done > "$S"
cat > $J/init.groovy.d/10-credentials.groovy <<'G'
import jenkins.model.Jenkins
import jenkins.install.InstallState
import hudson.security.*
import com.cloudbees.plugins.credentials.*
import com.cloudbees.plugins.credentials.domains.Domain
import com.cloudbees.plugins.credentials.impl.UsernamePasswordCredentialsImpl
def f = new File('/var/lib/jenkins/.setup-secrets')
def v = f.readLines().collect { new String(it.decodeBase64(), 'UTF-8') }
f.delete()
def j = Jenkins.instance
def realm = new HudsonPrivateSecurityRealm(false)
realm.createAccount('admin', v[2])
j.securityRealm = realm
def auth = new FullControlOnceLoggedInAuthorizationStrategy()
auth.allowAnonymousRead = false
j.authorizationStrategy = auth
def store = SystemCredentialsProvider.instance.store
store.getCredentials(Domain.global()).findAll { it.id == 'dockerhub' }.each { store.removeCredentials(Domain.global(), it) }
store.addCredentials(Domain.global(), new UsernamePasswordCredentialsImpl(CredentialsScope.GLOBAL, 'dockerhub', 'DockerHub', v[0], v[1]))
j.setInstallState(InstallState.INITIAL_SETUP_COMPLETED)
j.save()
G
chown jenkins:jenkins $J/init.groovy.d/10-credentials.groovy
unset DH_TOKEN JPW JPW2
echo "Restarting Jenkins..."; systemctl restart jenkins
for _ in $(seq 60); do [ -e "$S" ] || break; sleep 2; done
[ ! -e "$S" ] && echo "DONE: Jenkins account and DockerHub credential are saved." || { echo "Jenkins did not pick up the settings"; exit 1; }
