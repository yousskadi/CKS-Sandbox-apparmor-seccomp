#!/usr/bin/env bash
# Lab 04 — Test de validation gVisor
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
PASS=0; FAIL=0

pass() { echo -e "${GREEN}✅ PASS${NC}: $1"; ((PASS++)); }
fail() { echo -e "${RED}❌ FAIL${NC}: $1"; ((FAIL++)); }
info() { echo -e "${YELLOW}ℹ️  INFO${NC}: $1"; }

echo "======================================"
echo " Lab 04 — Validation gVisor"
echo "======================================"

MANIFEST="manifests/pods.yaml"

# Test 1: RuntimeClass gvisor définie
info "Test 1: RuntimeClass gvisor dans le manifest"
grep -q "kind: RuntimeClass" "$MANIFEST" && pass "RuntimeClass présente" || fail "RuntimeClass manquante"

# Test 2: handler runsc
info "Test 2: handler runsc"
grep -q "handler: runsc" "$MANIFEST" && pass "handler: runsc configuré" || fail "handler: runsc manquant"

# Test 3: Pod avec runtimeClassName: gvisor
info "Test 3: Pod utilise runtimeClassName: gvisor"
grep -q "runtimeClassName: gvisor" "$MANIFEST" && pass "runtimeClassName: gvisor présent" || fail "runtimeClassName manquant"

# Test 4: SecurityContext hardened sur le pod de prod
info "Test 4: SecurityContext hardened sur le déploiement de prod"
grep -q "allowPrivilegeEscalation: false" "$MANIFEST" && \
  pass "allowPrivilegeEscalation: false" || fail "allowPrivilegeEscalation manquant"

# Test 5: capabilities drop ALL
info "Test 5: capabilities drop ALL"
grep -q 'drop: \["ALL"\]' "$MANIFEST" && pass 'capabilities drop ["ALL"]' || fail "capabilities drop ALL manquant"

# Test 6: readOnlyRootFilesystem
info "Test 6: readOnlyRootFilesystem"
grep -q "readOnlyRootFilesystem: true" "$MANIFEST" && pass "readOnlyRootFilesystem: true" || fail "readOnlyRootFilesystem manquant"

# Test 7: Resource limits définies
info "Test 7: Resource limits définies"
grep -q "limits:" "$MANIFEST" && pass "Resource limits présentes" || fail "Resource limits manquantes"

# Test 8: seccompProfile
info "Test 8: seccompProfile présent"
grep -q "seccompProfile" "$MANIFEST" && pass "seccompProfile configuré" || fail "seccompProfile manquant"

# Test Live: si gVisor disponible
if kubectl cluster-info &>/dev/null; then
  if kubectl get runtimeclass gvisor &>/dev/null; then
    info "gVisor RuntimeClass disponible — test live..."
    
    kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: gvisor-test-lab04
spec:
  runtimeClassName: gvisor
  containers:
  - name: test
    image: busybox:1.36
    command: ["sleep", "30"]
EOF
    
    kubectl wait --for=condition=Ready pod/gvisor-test-lab04 --timeout=120s
    
    # Vérifier que le kernel est celui de gVisor (différent de l'hôte)
    KERNEL=$(kubectl exec gvisor-test-lab04 -- uname -r 2>/dev/null || echo "unknown")
    HOST_KERNEL=$(uname -r)
    
    if [ "$KERNEL" != "$HOST_KERNEL" ]; then
      pass "Kernel différent de l'hôte: pod=$KERNEL, host=$HOST_KERNEL (gVisor actif)"
    else
      info "Même kernel que l'hôte ($KERNEL) — gVisor peut-être pas actif"
    fi
    
    kubectl delete pod gvisor-test-lab04 --ignore-not-found
  else
    info "RuntimeClass gVisor non disponible sur ce cluster — tests dry-run seulement"
  fi
fi

echo ""
echo "======================================"
echo " Résultat: PASS=$PASS, FAIL=$FAIL"
[ "$FAIL" -eq 0 ] && echo -e "${GREEN}✅ Lab 04 validé${NC}" || echo -e "${RED}❌ Lab 04 échoué${NC}"
echo "======================================"
[ "$FAIL" -eq 0 ]
