# Lab 04 — gVisor : Kernel Virtuel pour les Containers

> **Durée** : 45-60 min  
> **Objectif** : Comprendre et déployer gVisor comme runtime sandbox dans Kubernetes  
> **Ce que ça protège** : Tous les syscalls Linux — gVisor implémente son propre kernel

---

## Concept : gVisor

gVisor est un **sandbox de container** développé par Google. Il implémente une couche kernel complète en espace utilisateur, interceptant et gérant tous les appels système avant qu'ils n'atteignent le kernel hôte.

```
┌──────────────────────────────────────────────────────────────┐
│                    NODE HOST                                 │
│                                                              │
│  ┌────────────────────────────────────────────┐             │
│  │              Container avec gVisor         │             │
│  │                                            │             │
│  │    Application                             │             │
│  │        │ syscall (ex: read, write)         │             │
│  │        ▼                                   │             │
│  │  ┌─────────────────────────────────┐       │             │
│  │  │         runsc (sentry)          │       │             │
│  │  │   Kernel Linux en Go/userspace  │       │             │
│  │  │   Intercepte TOUS les syscalls  │       │             │
│  │  └──────────────┬──────────────────┘       │             │
│  │                 │ (sous-ensemble limité)    │             │
│  └─────────────────┼────────────────────────  │             │
│                    ▼                           │             │
│           KERNEL LINUX HÔTE                   │             │
│        (surface réduite drastiquement)        │             │
│                                                              │
└──────────────────────────────────────────────────────────────┘
```

### Composants de gVisor

| Composant | Rôle |
|---|---|
| **runsc** | Runtime OCI (remplace runc) |
| **sentry** | Kernel en userspace (Go) — intercepte syscalls |
| **gofer** | Proxy d'accès aux fichiers |
| **Netstack** | Stack réseau en userspace |

### Modes de plateforme gVisor

| Mode | Mécanisme | Overhead |
|---|---|---|
| `ptrace` | Interception via ptrace | Élevé ~50-100% |
| `kvm` | Virtualisation légère | Modéré ~10-30% |
| `systrap` | Seccomp + signal | Faible ~10-20% (défaut) |

---

## Setup de l'environnement

### Installation de gVisor sur minikube

```bash
# Option 1 : minikube avec gVisor addon
minikube start --driver=docker
minikube addons enable gvisor

# Vérifier que runsc est disponible
minikube ssh "runsc --version"

# Vérifier la RuntimeClass créée par l'addon
kubectl get runtimeclass gvisor -o yaml
```

### Installation manuelle sur Ubuntu/Debian

```bash
# Sur le node worker :
minikube ssh

# Ajouter le repo gVisor
curl -fsSL https://gvisor.dev/archive.key | sudo gpg --dearmor -o /usr/share/keyrings/gvisor-archive-keyring.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/gvisor-archive-keyring.gpg] https://storage.googleapis.com/gvisor/releases release main" | sudo tee /etc/apt/sources.list.d/gvisor.list

sudo apt-get update && sudo apt-get install -y runsc

# Configurer containerd pour utiliser runsc
cat >> /etc/containerd/config.toml <<EOF
[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.runsc]
  runtime_type = "io.containerd.runsc.v1"
EOF

sudo systemctl restart containerd
exit
```

---

## Étape 1 — Créer la RuntimeClass

```bash
kubectl apply -f manifests/00-runtimeclass.yaml
kubectl get runtimeclass
```

---

## Étape 2 — Déployer un pod avec gVisor

```bash
kubectl apply -f manifests/01-gvisor-pod.yaml
kubectl wait --for=condition=Ready pod/gvisor-pod --timeout=120s

kubectl exec -it gvisor-pod -- sh
```

### Prouver qu'on est dans gVisor

```bash
# La version du kernel est celle de gVisor, pas de l'hôte !
uname -r
# → 4.4.0 (version émulée par gVisor, pas le kernel hôte)

# /proc/version montre gVisor
cat /proc/version
# → Linux version 4.4.0 #1 SMP Sun Jan 10 15:06:54 PST 2016

# dmesg montre le boot gVisor
dmesg | head -5
# → gVisor logs...

# Comparer avec un pod normal
exit
```

```bash
kubectl exec -it normal-pod -- uname -r
# → 5.x.x (vrai kernel hôte)
```

### Tenter les attaques du Lab 01

```bash
kubectl exec -it gvisor-pod -- sh

# Tenter de monter un filesystem
mount -t tmpfs tmpfs /tmp/test 2>&1
# → mount: permission denied (gVisor intercepte et refuse)

# Tenter nsenter
nsenter --target 1 --mount 2>&1
# → nsenter: cannot open /proc/1/ns/mnt: No such file or directory
# → gVisor fournit son propre /proc, isolé

# Regarder les processus
ps aux
# → Seulement les processus DANS le sandbox gVisor
# → Impossible de voir les processus de l'hôte

# Tenter de lire /proc/1 de l'hôte
cat /proc/1/cmdline
# → On ne voit que le PID 1 du sandbox gVisor, pas de l'hôte

exit
```

---

## Étape 3 — Benchmark performance gVisor vs normal

```bash
kubectl apply -f manifests/02-benchmark.yaml

# Benchmark I/O (gVisor est plus lent sur I/O intensive)
kubectl exec -it gvisor-bench -- sh -c "
time dd if=/dev/zero of=/tmp/test bs=1M count=100
"

kubectl exec -it normal-bench -- sh -c "
time dd if=/dev/zero of=/tmp/test bs=1M count=100
"
```

> 💡 **Note** : gVisor a ~10-30% d'overhead sur CPU, et peut être plus significatif sur I/O lourde. À peser selon votre workload.

---

## Étape 4 — Déploiement production-like

```bash
kubectl apply -f manifests/03-production-deployment.yaml
```

Ce déploiement inclut :
- RuntimeClass gVisor
- Seccomp RuntimeDefault (double couche)
- SecurityContext hardened
- Resource limits
- NetworkPolicy

---

## Étape 5 — Quels workloads pour gVisor ?

### ✅ Idéal pour gVisor

- Applications **multi-tenants** (SaaS, FaaS)
- Code utilisateur **non approuvé** 
- Workloads avec **syscalls imprévisibles**
- APIs publiques exposées à internet

### ⚠️ À éviter avec gVisor

- **Databases** (PostgreSQL, MySQL) — I/O intensive
- **Machine Learning** (CUDA/GPU — non supporté nativement)
- **eBPF** workloads
- Applications nécessitant **ptrace** (certains debuggers, profilers)

---

## Nettoyage

```bash
kubectl delete -f manifests/
```

---

## ✅ Test de validation

```bash
chmod +x test.sh && ./test.sh
```
