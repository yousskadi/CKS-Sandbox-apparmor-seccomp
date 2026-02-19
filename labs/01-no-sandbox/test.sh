#!/usr/bin/env bash
# Lab 01 — Test de validation
set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
NC='\033[0m'

pass() { echo -e "${GREEN}✅ PASS${NC}: $1"; }
fail() { echo -e "${RED}❌ FAIL${NC}: $1"; }
info() { echo -e "${YELLOW}ℹ️  INFO${NC}: $1"; }

echo "======================================"
echo " Lab 01 — Validation surface d'attaque"
echo "======================================"

# Test 1: safe-pod tourne en non-root
info "Test 1: safe-pod tourne en non-root"
kubectl apply -f manifests/01-safe-pod.yaml --dry-run=client -o yaml | \
  grep -q "runAsNonRoot: true" && pass "runAsNonRoot configuré" || fail "runAsNonRoot manquant"

# Test 2: safe-pod a allowPrivilegeEscalation: false
info "Test 2: safe-pod a allowPrivilegeEscalation: false"
kubectl apply -f manifests/01-safe-pod.yaml --dry-run=client -o yaml | \
  grep -q "allowPrivilegeEscalation: false" && pass "allowPrivilegeEscalation=false" || fail "allowPrivilegeEscalation manquant"

# Test 3: privileged-pod a bien privileged: true (pour le lab)
info "Test 3: privileged-pod marqué comme dangereux"
grep -q "privileged: true" manifests/03-privileged-pod.yaml && \
  pass "privileged=true présent (pour démo uniquement)" || fail "manifest incorrect"

# Test 4: Le manifest privilegié a un warning
info "Test 4: Warnings présents dans les manifests dangereux"
grep -q "LAB ONLY\|DO NOT USE IN PRODUCTION" manifests/03-privileged-pod.yaml && \
  pass "Warning présent" || fail "Warning manquant"

# Test 5: Live - si cluster disponible
if kubectl cluster-info &>/dev/null; then
  info "Cluster détecté — tests live..."
  
  kubectl apply -f manifests/01-safe-pod.yaml
  kubectl wait --for=condition=Ready pod/safe-pod --timeout=60s
  
  # Vérifier que le pod tourne bien en non-root
  UID_IN_POD=$(kubectl exec safe-pod -- id -u)
  if [ "$UID_IN_POD" -ne 0 ]; then
    pass "safe-pod tourne avec UID=$UID_IN_POD (non-root)"
  else
    fail "safe-pod tourne en root !"
  fi
  
  kubectl delete -f manifests/01-safe-pod.yaml --ignore-not-found
else
  info "Pas de cluster disponible — tests dry-run uniquement"
fi

echo ""
echo "======================================"
echo " Lab 01 terminé"
echo "======================================"
