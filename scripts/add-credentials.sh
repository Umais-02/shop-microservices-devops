#!/usr/bin/env bash
# Run this yourself on the server. It asks for your DockerHub token and a new
# Jenkins password, stores them in Jenkins, and never prints or keeps them.
set -euo pipefail
[ "$(id -u)" = 0 ] || exec sudo "$0" "$@"
clean() { printf %s "$1" | sed 's/\x1b\[20[01]~//g' | tr -d '[:space:]'; }
# Exit status: 0 = login accepted and may push, 1 = login refused, 2 = accepted but read-only
check_dockerhub() {
  local reply
  reply=$(printf 'user = "%s:%s"\n' "$DH_USER" "$DH_TOKEN" | curl -fsS -K - \
    "https://auth.docker.io/token?service=registry.docker.io&scope=repository:$DH_USER/shop-web:pull,push" 2>/dev/null) || return 1
  printf %s "$reply" | python3 -c '
import base64, json, sys
part = json.load(sys.stdin)["token"].split(".")[1]
access = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4))).get("access", [])
sys.exit(0 if any("push" in a["actions"] for a in access) else 2)'
}
while :; do
  read -rp  "DockerHub username (not your email): " DH_USER; DH_USER=$(clean "$DH_USER" | tr 'A-Z' 'a-z')
  read -rsp "Paste DockerHub token (hidden): " DH_TOKEN; echo; DH_TOKEN=$(clean "$DH_TOKEN")
  echo "Received ${#DH_TOKEN} characters. Checking with DockerHub..."
  [ -n "$DH_USER" ] && [ -n "$DH_TOKEN" ] || { echo "Both are needed. Try again."; continue; }
  rc=0; check_dockerhub || rc=$?
  case $rc in
    0) echo "DockerHub login OK."; break ;;
    2) echo "This token is read-only. Create one with Read & Write access and try again." ;;
    *) echo "DockerHub refused this username and token. Try again (Ctrl+C to stop)." ;;
  esac
done
JPW=""
if compgen -G "/var/lib/jenkins/users/admin_*" >/dev/null; then
  echo "Your Jenkins password stays as it is."
else
  while :; do
    read -rsp "Choose a Jenkins password for user 'admin' (hidden): " JPW; echo
    read -rsp "Repeat the Jenkins password: " JPW2; echo
    [ "$JPW" = "$JPW2" ] && [ ${#JPW} -ge 10 ] && break
    echo "Passwords must match and have 10+ characters. Try again."
  done
fi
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
if (v.size() > 2 && v[2]) {
  def realm = new HudsonPrivateSecurityRealm(false)
  realm.createAccount('admin', v[2])
  j.securityRealm = realm
  def auth = new FullControlOnceLoggedInAuthorizationStrategy()
  auth.allowAnonymousRead = false
  j.authorizationStrategy = auth
}
def store = SystemCredentialsProvider.instance.store
store.getCredentials(Domain.global()).findAll { it.id == 'dockerhub' }.each { store.removeCredentials(Domain.global(), it) }
store.addCredentials(Domain.global(), new UsernamePasswordCredentialsImpl(CredentialsScope.GLOBAL, 'dockerhub', 'DockerHub', v[0], v[1]))
j.setInstallState(InstallState.INITIAL_SETUP_COMPLETED)
j.save()
G
chown jenkins:jenkins $J/init.groovy.d/10-credentials.groovy
unset DH_TOKEN JPW JPW2 || true
echo "Restarting Jenkins..."; systemctl restart jenkins
for _ in $(seq 60); do [ -e "$S" ] || break; sleep 2; done
[ ! -e "$S" ] && echo "DONE: Jenkins account and DockerHub credential are saved." || { echo "Jenkins did not pick up the settings"; exit 1; }
