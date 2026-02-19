#!/usr/bin/env bash
# Lab 05 — Test de validation Kata Containers
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
PASS=0; FAIL=0

pass() { echo -e "${GREEN}✅ PASS${NC}: $1"; ((PASS++)); }
fail() { echo -e "${RED}❌ FAIL${NC}: $1"; ((FAIL++)); }
info() { echo -e "${YELLOW}ℹ️  INFO${NC}: $1"; }

echo "======================================"
echo " Lab 05 — Validation Kata Containers"
echo "======================================"

MANIFEST="manifests/pods.yaml"

# Test 1: RuntimeClass kata définie
info "Test 1: RuntimeClass kata dans le manifest"
grep -q "kind: RuntimeClass" "$MANIFEST" && pass "RuntimeClass kata présente" || fail "RuntimeClass kata manquante"

# Test 2: handler kata
info "Test 2: handler kata"
grep -q "handler: kata" "$MANIFEST" && pass "handler: kata configuré" || fail "handler: kata manquant"

# Test 3: Pod utilise runtimeClassName: kata
info "Test 3: Pod utilise runtimeClassName: kata"
grep -q "runtimeClassName: kata" "$MANIFEST" && pass "runtimeClassName: kata présent" || fail "runtimeClassName manquant"

# Test 4: NodeSelector pour nodes Kata
info "Test 4: nodeSelector kata-containers"
grep -q "kata-containers" "$MANIFEST" && pass "nodeSelector kata-containers présent" || \
  info "nodeSelector kata-containers absent (optionnel mais recommandé)"

# Test 5: SecurityContext
info "Test 5: SecurityContext présent"
grep -q "securityContext:" "$MANIFEST" && pass "securityContext présent" || fail "securityContext manquant"

# Test 6: Resources limits
info "Test 6: Resource limits"
grep -q "limits:" "$MANIFEST" && pass "Resource limits présentes" || fail "Resource limits manquantes"

echo ""
echo "======================================"
echo " Résultat: PASS=$PASS, FAIL=$FAIL"
[ "$FAIL" -eq 0 ] && echo -e "${GREEN}✅ Lab 05 validé${NC}" || echo -e "${RED}❌ Lab 05 échoué${NC}"
echo "======================================"
[ "$FAIL" -eq 0 ]
