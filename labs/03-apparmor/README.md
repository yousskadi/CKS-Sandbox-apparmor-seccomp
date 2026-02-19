# Lab 03 — AppArmor : Contrôle d'Accès Mandatoire

> **Durée** : 30-45 min  
> **Objectif** : Restreindre l'accès aux fichiers, capabilities et réseau avec AppArmor  
> **Ce que ça protège** : accès fichiers sensibles, capabilities Linux, réseau non autorisé

---

## Concept : AppArmor (Application Armor)

AppArmor est un **LSM (Linux Security Module)** qui implémente le **MAC** (Mandatory Access Control). Contrairement à DAC (chmod/chown), l'admin peut imposer des règles que même root ne peut pas outrepasser.

```
           Container Process (même root)
                      │
                      │ tente d'ouvrir /etc/shadow
                      ▼
           ┌──────────────────────┐
           │   APPARMOR LSM HOOK  │
           │  ┌────────────────┐  │
           │  │ Profil actif ? │  │
           │  │ /etc/shadow    │  │
           │  │ → DENY         │  │
           │  └────────────────┘  │
           └──────────┬───────────┘
                      │ EPERM
                      ▼
                  Application
                 (Permission denied)
```

### AppArmor vs Seccomp

| | AppArmor | Seccomp |
|---|---|---|
| **Niveau** | Ressources (fichiers, réseau, caps) | Syscalls |
| **Granularité** | Chemin fichier, network socket | Numéro syscall + args |
| **Complémentarité** | Oui — ils se cumulent | Oui |
| **Activation** | Profil chargé sur node | Profil JSON sur node/pod |
| **Vérification** | `aa-status` | `/proc/PID/status` (Seccomp:) |

---

## Étape 1 — Vérifier AppArmor sur le node

```bash
# Sur le node (minikube ssh)
minikube ssh

# Vérifier que AppArmor est actif
aa-status | head -20
# → On voit les profils chargés

# Voir le profil Docker/containerd par défaut
cat /etc/apparmor.d/docker-default 2>/dev/null | head -40

exit
```

---

## Étape 2 — Container sans AppArmor vs avec AppArmor

### Sans profil

```bash
kubectl apply -f manifests/01-no-apparmor.yaml
kubectl exec -it no-apparmor-pod -- sh

# Créer un fichier dans /tmp (autorisé)
echo "test" > /tmp/test.txt && cat /tmp/test.txt

# Tenter de lire /proc/sysrq-trigger (fichier sensible hôte)
# Note: nécessite privileged pour vraiment y accéder
cat /proc/sysrq-trigger 2>&1

exit
```

### Avec profil AppArmor restrictif

```bash
# D'abord, charger le profil sur le node
minikube ssh "sudo apparmor_parser -r -W /etc/apparmor.d/k8s-nginx-sandbox" || \
  ./scripts/load-profile.sh

kubectl apply -f manifests/02-with-apparmor.yaml
kubectl exec -it apparmor-pod -- sh

# Autorisé : opérations normales
ls /tmp
echo "hello" > /tmp/test.txt

# Bloqué par AppArmor
cat /proc/sysrq-trigger 2>&1
# → Permission denied

# Tentative d'écriture dans /etc (non permis par le profil)
echo "malicious" >> /etc/hosts 2>&1
# → Permission denied ✅

exit
```

---

## Étape 3 — Écrire un profil AppArmor

### Structure d'un profil

```bash
cat profiles/k8s-nginx-sandbox
```

Le profil expliqué :

```
#include <tunables/global>

profile k8s-nginx-sandbox flags=(attach_disconnected,mediate_deleted) {
  
  # Inclure les abstractions communes (réseau, base)
  #include <abstractions/base>
  #include <abstractions/nginx>
  
  # ✅ Permettre : exécution des binaires nginx
  /usr/sbin/nginx                    rix,
  /usr/lib/nginx/**                  rix,
  
  # ✅ Permettre : lecture des fichiers de config nginx
  /etc/nginx/**                      r,
  /etc/ssl/**                        r,
  
  # ✅ Permettre : lecture/écriture dans les répertoires web
  /var/www/html/**                   r,
  /var/log/nginx/**                  rw,
  /var/run/nginx.pid                 rw,
  
  # ✅ Permettre : accès réseau TCP (écouter sur 80/443)
  network inet tcp,
  network inet6 tcp,
  
  # ❌ Interdire tout accès à /proc/sys/
  deny /proc/sys/**                  rwklx,
  
  # ❌ Interdire lecture des fichiers sensibles
  deny /etc/shadow                   rwklx,
  deny /etc/passwd                   rwklx,
  
  # ❌ Interdire montage
  deny mount,
  
  # ❌ Pas d'accès aux devices
  deny /dev/**                       rwklx,
  
  # Capabilities autorisées (minimales)
  capability net_bind_service,      # port < 1024
  capability setuid,
  capability setgid,
  
  # Tout le reste est refusé implicitement
}
```

---

## Étape 4 — Génération automatique de profil (aa-genprof)

```bash
minikube ssh

# Mode apprentissage : exécuter l'app en mode complain
aa-genprof nginx
# → Lance nginx et enregistre tous les accès

# Une fois l'app testée, générer le profil :
# aa-logprof → analyse les logs et suggère les règles

# En mode complain (log sans bloquer)
aa-complain /etc/apparmor.d/k8s-nginx-sandbox
journalctl -f | grep apparmor  # Voir ce qui serait bloqué

# Repasser en enforce (bloquer)
aa-enforce /etc/apparmor.d/k8s-nginx-sandbox
```

---

## Étape 5 — AppArmor dans Kubernetes 1.30+

Depuis K8s 1.30, AppArmor est natif dans le SecurityContext :

```yaml
# Ancienne méthode (annotation — K8s < 1.30)
metadata:
  annotations:
    container.apparmor.security.beta.kubernetes.io/nginx: localhost/k8s-nginx-sandbox

# Nouvelle méthode (K8s >= 1.30) — GA
spec:
  containers:
  - name: nginx
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: k8s-nginx-sandbox
```

```bash
# Déployer avec la nouvelle API
kubectl apply -f manifests/03-apparmor-k8s130.yaml

# Vérifier
kubectl get pod apparmor-new-pod \
  -o jsonpath='{.spec.containers[0].securityContext.appArmorProfile}' | jq .
```

---

## Combinaison AppArmor + Seccomp : défense en profondeur

```bash
kubectl apply -f manifests/04-combined-sandbox.yaml
```

```yaml
# Les deux ensemble = double couche de protection
spec:
  securityContext:
    seccompProfile:
      type: Localhost
      localhostProfile: web-app-seccomp.json  # Filtre les syscalls
  containers:
  - name: app
    securityContext:
      appArmorProfile:
        type: Localhost
        localhostProfile: k8s-nginx-sandbox   # Filtre fichiers/caps/réseau
      allowPrivilegeEscalation: false
      readOnlyRootFilesystem: true
      runAsNonRoot: true
      runAsUser: 101
      capabilities:
        drop: ["ALL"]
        add: ["NET_BIND_SERVICE"]
```

---

## Nettoyage

```bash
kubectl delete -f manifests/
minikube ssh "sudo apparmor_parser --remove k8s-nginx-sandbox"
```

---

## ✅ Test de validation

```bash
chmod +x test.sh && ./test.sh
```
