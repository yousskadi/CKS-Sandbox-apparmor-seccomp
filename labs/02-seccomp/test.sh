#!/usr/bin/env bash
# Lab 02 — Test de validation Seccomp
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
PASS=0; FAIL=0

pass() { echo -e "${GREEN}✅ PASS${NC}: $1"; ((PASS++)); }
fail() { echo -e "${RED}❌ FAIL${NC}: $1"; ((FAIL++)); }
info() { echo -e "${YELLOW}ℹ️  INFO${NC}: $1"; }

echo "======================================"
echo " Lab 02 — Validation Seccomp"
echo "======================================"

# Test 1: Profil JSON valide
info "Test 1: Validation JSON du profil seccomp"
if python3 -c "import json; json.load(open('profiles/web-app-seccomp.json'))" 2>/dev/null; then
  pass "Profil JSON valide"
else
  fail "Profil JSON invalide"
fi

# Test 2: defaultAction restrictif
info "Test 2: defaultAction = SCMP_ACT_ERRNO"
DEFAULT=$(python3 -c "import json; d=json.load(open('profiles/web-app-seccomp.json')); print(d['defaultAction'])")
if [ "$DEFAULT" = "SCMP_ACT_ERRNO" ]; then
  pass "defaultAction=SCMP_ACT_ERRNO (deny by default)"
else
  fail "defaultAction=$DEFAULT (devrait être SCMP_ACT_ERRNO)"
fi

# Test 3: mount est bloqué
info "Test 3: Vérifier que mount est bloqué"
if python3 -c "
import json, sys
p = json.load(open('profiles/web-app-seccomp.json'))
for r in p.get('syscalls', []):
  if 'mount' in r.get('names', []) and r['action'] in ['SCMP_ACT_ALLOW']:
    sys.exit(1)
print('mount not allowed')
"; then
  pass "mount non présent dans l'allowlist"
else
  fail "mount est dans l'allowlist !"
fi

# Test 4: ptrace est bloqué
info "Test 4: Vérifier que ptrace est bloqué"
if python3 -c "
import json, sys
p = json.load(open('profiles/web-app-seccomp.json'))
for r in p.get('syscalls', []):
  if 'ptrace' in r.get('names', []) and r['action'] == 'SCMP_ACT_ALLOW':
    sys.exit(1)
print('ptrace not allowed')
"; then
  pass "ptrace non présent dans l'allowlist"
else
  fail "ptrace est dans l'allowlist !"
fi

# Test 5: Le manifest runtime-default utilise bien RuntimeDefault
info "Test 5: Manifest utilise RuntimeDefault"
if grep -q "type: RuntimeDefault" manifests/pods.yaml; then
  pass "type: RuntimeDefault présent dans les manifests"
else
  fail "type: RuntimeDefault manquant"
fi

# Test 6: Live si cluster disponible
if kubectl cluster-info &>/dev/null; then
  info "Cluster disponible — test live..."
  
  kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: seccomp-test-lab02
spec:
  securityContext:
    seccompProfile:
      type: RuntimeDefault
  containers:
  - name: app
    image: busybox:1.36
    command: ["sleep", "30"]
EOF
  
  kubectl wait --for=condition=Ready pod/seccomp-test-lab02 --timeout=60s
  
  # Vérifier Seccomp activé (valeur 2 = filtre actif)
  SECCOMP_STATUS=$(kubectl exec seccomp-test-lab02 -- sh -c \
    "grep Seccomp /proc/1/status | awk '{print \$2}'" 2>/dev/null || echo "unknown")
  
  if [ "$SECCOMP_STATUS" = "2" ]; then
    pass "Seccomp filter actif (valeur=2)"
  else
    info "Seccomp status=$SECCOMP_STATUS (2=filter, 0=off, 1=strict)"
  fi
  
  kubectl delete pod seccomp-test-lab02 --ignore-not-found
fi

echo ""
echo "======================================"
echo " Résultat: PASS=$PASS, FAIL=$FAIL"
[ "$FAIL" -eq 0 ] && echo -e "${GREEN}✅ Lab 02 validé${NC}" || echo -e "${RED}❌ Lab 02 échoué${NC}"
echo "======================================"
[ "$FAIL" -eq 0 ]
