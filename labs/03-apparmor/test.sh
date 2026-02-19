#!/usr/bin/env bash
# Lab 03 — Test de validation AppArmor
set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
PASS=0; FAIL=0

pass() { echo -e "${GREEN}✅ PASS${NC}: $1"; ((PASS++)); }
fail() { echo -e "${RED}❌ FAIL${NC}: $1"; ((FAIL++)); }
info() { echo -e "${YELLOW}ℹ️  INFO${NC}: $1"; }

echo "======================================"
echo " Lab 03 — Validation AppArmor"
echo "======================================"

PROFILE="profiles/k8s-nginx-sandbox"

# Test 1: Le fichier de profil existe
info "Test 1: Profil AppArmor existe"
[ -f "$PROFILE" ] && pass "Profil présent: $PROFILE" || { fail "Profil manquant: $PROFILE"; exit 1; }

# Test 2: Syntaxe AppArmor valide (si apparmor_parser disponible)
info "Test 2: Syntaxe AppArmor"
if command -v apparmor_parser &>/dev/null; then
  if apparmor_parser --preprocess "$PROFILE" &>/dev/null; then
    pass "Syntaxe AppArmor valide"
  else
    fail "Syntaxe AppArmor invalide"
  fi
else
  info "apparmor_parser non disponible — validation syntaxique skippée"
fi

# Test 3: deny mount présent
info "Test 3: deny mount"
grep -q "deny mount" "$PROFILE" && pass "deny mount présent" || fail "deny mount manquant"

# Test 4: deny ptrace ou restriction proc/sys
info "Test 4: Restriction ptrace/proc"
if grep -qE "deny ptrace|deny /proc/sys" "$PROFILE"; then
  pass "Restriction ptrace/proc présente"
else
  fail "Restriction ptrace/proc manquante"
fi

# Test 5: Protection fichiers sensibles
info "Test 5: Protection /etc/shadow"
grep -q "deny /etc/shadow" "$PROFILE" && pass "deny /etc/shadow présent" || fail "deny /etc/shadow manquant"

# Test 6: Capabilities minimales
info "Test 6: Capabilities déclarées"
grep -q "capability" "$PROFILE" && pass "Capabilities déclarées dans le profil" || fail "Capabilities manquantes"

# Test 7: Réseau autorisé pour nginx
info "Test 7: Accès réseau autorisé (nginx a besoin de TCP)"
grep -q "network inet tcp" "$PROFILE" && pass "network inet tcp autorisé" || fail "network inet tcp manquant"

# Test 8: Le manifest utilise l'annotation ou securityContext AppArmor
info "Test 8: Manifests utilisent AppArmor"
if grep -qE "apparmor|appArmorProfile" manifests/pods.yaml; then
  pass "AppArmor configuré dans les manifests"
else
  fail "AppArmor absent des manifests"
fi

echo ""
echo "======================================"
echo " Résultat: PASS=$PASS, FAIL=$FAIL"
[ "$FAIL" -eq 0 ] && echo -e "${GREEN}✅ Lab 03 validé${NC}" || echo -e "${RED}❌ Lab 03 échoué${NC}"
echo "======================================"
[ "$FAIL" -eq 0 ]
