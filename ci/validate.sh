#!/usr/bin/env bash
# CI/CD Global Validator — tous les labs
set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

PASS_COUNT=0
FAIL_COUNT=0

pass() { echo -e "${GREEN}✅ PASS${NC}: $1"; ((PASS_COUNT++)); }
fail() { echo -e "${RED}❌ FAIL${NC}: $1"; ((FAIL_COUNT++)); }
info() { echo -e "${YELLOW}ℹ️  INFO${NC}: $1"; }
section() { echo -e "\n${BLUE}═══ $1 ═══${NC}"; }

echo "================================================"
echo " CKS Sandboxing — Validation CI/CD"
echo "================================================"

# === VALIDATION DES MANIFESTS YAML ===
section "Validation YAML (kubectl dry-run)"

for yaml_file in labs/*/manifests/*.yaml; do
  if kubectl apply -f "$yaml_file" --dry-run=client -o yaml &>/dev/null; then
    pass "Manifest valide: $yaml_file"
  else
    fail "Manifest invalide: $yaml_file"
  fi
done

# === VALIDATION SÉCURITÉ DES MANIFESTS ===
section "Audit sécurité des manifests"

# Vérifier que les pods "safe" n'ont pas de privileged=true
for safe_manifest in labs/01-no-sandbox/manifests/01-safe-pod.yaml; do
  if grep -q "privileged: true" "$safe_manifest"; then
    fail "Safe pod ne devrait pas avoir privileged=true : $safe_manifest"
  else
    pass "Safe pod sans privileged : $safe_manifest"
  fi
done

# Vérifier que les pods de production ont runAsNonRoot
for prod_manifest in labs/04-gvisor/manifests/pods.yaml labs/05-kata/manifests/pods.yaml; do
  if grep -q "runAsNonRoot: true" "$prod_manifest"; then
    pass "runAsNonRoot configuré : $prod_manifest"
  else
    fail "runAsNonRoot manquant dans : $prod_manifest"
  fi
done

# Vérifier que les pods de production ont allowPrivilegeEscalation: false
for prod_manifest in labs/04-gvisor/manifests/pods.yaml labs/05-kata/manifests/pods.yaml; do
  if grep -q "allowPrivilegeEscalation: false" "$prod_manifest"; then
    pass "allowPrivilegeEscalation=false : $prod_manifest"
  else
    fail "allowPrivilegeEscalation manquant : $prod_manifest"
  fi
done

# Vérifier que les pods prod ont seccompProfile
for prod_manifest in labs/04-gvisor/manifests/pods.yaml; do
  if grep -q "seccompProfile" "$prod_manifest"; then
    pass "seccompProfile présent : $prod_manifest"
  else
    fail "seccompProfile absent : $prod_manifest"
  fi
done

# === VALIDATION DES PROFILS SECCOMP ===
section "Validation profils Seccomp"

for profile in labs/02-seccomp/profiles/*.json; do
  if python3 -c "import json; json.load(open('$profile'))" 2>/dev/null; then
    # Vérifier que mount est bloqué
    if grep -q '"mount"' "$profile"; then
      pass "Profil bloque mount : $profile"
    else
      fail "Profil ne bloque pas mount : $profile"
    fi
    # Vérifier que ptrace est bloqué
    if grep -q '"ptrace"' "$profile"; then
      pass "Profil bloque ptrace : $profile"
    else
      fail "Profil ne bloque pas ptrace : $profile"
    fi
    # Vérifier defaultAction
    if grep -q '"SCMP_ACT_ERRNO"' "$profile"; then
      pass "defaultAction=SCMP_ACT_ERRNO (deny-by-default) : $profile"
    else
      fail "defaultAction non restrictif : $profile"
    fi
  else
    fail "JSON invalide : $profile"
  fi
done

# === VALIDATION DES PROFILS APPARMOR ===
section "Validation profils AppArmor"

for profile in labs/03-apparmor/profiles/*; do
  if [ -f "$profile" ]; then
    if grep -q "deny mount" "$profile"; then
      pass "Profil AppArmor bloque mount : $profile"
    else
      fail "Profil AppArmor ne bloque pas mount : $profile"
    fi
    if grep -q "deny ptrace\|deny /proc/sys" "$profile"; then
      pass "Profil AppArmor restreint proc/ptrace : $profile"
    else
      fail "Profil AppArmor manque restriction proc/ptrace : $profile"
    fi
    if grep -q 'deny /etc/shadow\|deny /root' "$profile"; then
      pass "Profil AppArmor protège fichiers sensibles : $profile"
    else
      fail "Profil AppArmor ne protège pas les fichiers sensibles : $profile"
    fi
  fi
done

# === VALIDATION RUNTIMECLASS ===
section "Validation RuntimeClass"

for rc_file in labs/04-gvisor/manifests/pods.yaml labs/05-kata/manifests/pods.yaml; do
  if grep -q "runtimeClassName:" "$rc_file"; then
    RUNTIME=$(grep "runtimeClassName:" "$rc_file" | head -1 | awk '{print $2}')
    pass "RuntimeClass configurée ($RUNTIME) : $rc_file"
  else
    fail "RuntimeClass manquante : $rc_file"
  fi
done

# === VALIDATION SCRIPTS DE TEST ===
section "Validation scripts de test"

for test_script in labs/*/test.sh; do
  if [ -x "$test_script" ]; then
    pass "Script exécutable : $test_script"
  else
    fail "Script non exécutable : $test_script (chmod +x requis)"
  fi
done

# === RÉSUMÉ ===
echo ""
echo "================================================"
echo " RÉSUMÉ"
echo "================================================"
echo -e " Succès : ${GREEN}${PASS_COUNT}${NC}"
echo -e " Échecs : ${RED}${FAIL_COUNT}${NC}"
echo "================================================"

if [ "$FAIL_COUNT" -gt 0 ]; then
  echo -e "${RED}❌ Validation échouée${NC}"
  exit 1
else
  echo -e "${GREEN}✅ Validation réussie${NC}"
  exit 0
fi
