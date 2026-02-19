# Lab 05 — Kata Containers : Isolation VM Légère

> **Durée** : 45-60 min  
> **Objectif** : Déployer Kata Containers pour une isolation maximale via VM légère  
> **Ce que ça protège** : Isolation hardware complète, kernel dédié par pod

---

## Concept : Kata Containers

Kata Containers fournit **l'isolation d'une VM** avec **la légèreté d'un container**. Chaque pod tourne dans une micro-VM dédiée avec son propre kernel.

```
┌─────────────────────────────────────────────────────────────────┐
│                    NODE HOST                                    │
│                                                                 │
│  ┌──────────────────────────────────────────────────────────┐  │
│  │              HYPERVISEUR (QEMU / Cloud-Hypervisor)       │  │
│  │                                                          │  │
│  │  ┌───────────────────────────┐  ┌────────────────────┐  │  │
│  │  │     micro-VM Pod A        │  │   micro-VM Pod B   │  │  │
│  │  │  ┌─────────────────────┐  │  │  ┌──────────────┐  │  │  │
│  │  │  │  kernel Linux dédié │  │  │  │ kernel Linux │  │  │  │
│  │  │  └────────┬────────────┘  │  │  │   dédié      │  │  │  │
│  │  │           │               │  │  └──────────────┘  │  │  │
│  │  │  ┌────────▼────────────┐  │  │                    │  │  │
│  │  │  │    Container(s)     │  │  │    Container(s)    │  │  │
│  │  │  └─────────────────────┘  │  └────────────────────┘  │  │
│  │  └───────────────────────────┘                           │  │
│  └──────────────────────────────────────────────────────────┘  │
│                    KERNEL LINUX HÔTE                           │
└─────────────────────────────────────────────────────────────────┘
```

### Kata vs gVisor

| | gVisor | Kata Containers |
|---|---|---|
| **Isolation** | Kernel userspace (Go) | Vraie VM (QEMU/KVM) |
| **Compatibilité syscalls** | Sous-ensemble | Complète (vrai kernel) |
| **Overhead boot** | Faible | ~100-500ms |
| **Overhead I/O** | Modéré | Faible (virtio) |
| **Support GPU** | Limité | Oui (vGPU) |
| **Cas d'usage** | Apps légères untrusted | Workloads lourds untrusted |

### Hyperviseurs supportés

| Hyperviseur | Plateforme | Use case |
|---|---|---|
| QEMU | Baremetal/VM | Universel |
| Cloud Hypervisor | Cloud | Performance |
| Firecracker (AWS) | AWS EC2 | Lambda-like |
| ACRN | Edge IoT | Embarqué |

---

## Setup de l'environnement

### Prérequis hardware

```bash
# Vérifier la virtualisation imbriquée (pour minikube)
grep -E 'vmx|svm' /proc/cpuinfo | head -1
# → doit retourner du contenu

# Sur le node :
minikube ssh "egrep -c '(vmx|svm)' /proc/cpuinfo"
# → > 0 signifie OK
```

### Installation Kata sur le node

```bash
minikube ssh

# Télécharger l'installateur Kata
KATA_VERSION=$(curl -s https://api.github.com/repos/kata-containers/kata-containers/releases/latest | grep tag_name | cut -d'"' -f4)
curl -OL "https://github.com/kata-containers/kata-containers/releases/download/${KATA_VERSION}/kata-static-${KATA_VERSION}-amd64.tar.xz"
tar -xf kata-static-${KATA_VERSION}-amd64.tar.xz -C /

# Configurer containerd pour Kata
cat >> /etc/containerd/config.toml <<EOF
[plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kata]
  runtime_type = "io.containerd.kata.v2"
  [plugins."io.containerd.grpc.v1.cri".containerd.runtimes.kata.options]
    ConfigPath = "/opt/kata/share/defaults/kata-containers/configuration.toml"
EOF

sudo systemctl restart containerd

# Tester l'installation
kata-runtime check
exit
```

---

## Étape 1 — Créer la RuntimeClass Kata

```bash
kubectl apply -f manifests/00-runtimeclass.yaml
kubectl get runtimeclass
```

---

## Étape 2 — Pod avec Kata Containers

```bash
kubectl apply -f manifests/01-kata-pod.yaml
kubectl wait --for=condition=Ready pod/kata-pod --timeout=180s

kubectl exec -it kata-pod -- sh
```

### Prouver l'isolation VM

```bash
# Le kernel est celui de la micro-VM, pas de l'hôte !
uname -r
# → Kernel Kata (peut différer de l'hôte)

# /proc/cpuinfo montre la VM
cat /proc/cpuinfo | grep "model name" | head -1
# → QEMU Virtual CPU

# dmesg montre le boot d'une vraie VM
dmesg | grep "Booting"

# Impossible d'échapper au kernel hôte — on a notre propre kernel
ls /proc/1/ns/
# → Namespaces de la micro-VM uniquement

exit
```

---

## Étape 3 — Comparaison des temps de démarrage

```bash
# Timer pod normal
time kubectl run timer-normal --image=busybox --rm -it --restart=Never -- echo "ready"

# Timer pod Kata
time kubectl run timer-kata --image=busybox --rm -it --restart=Never \
  --overrides='{"spec":{"runtimeClassName":"kata"}}' -- echo "ready"

# Kata prend ~100-500ms de plus (boot VM)
```

---

## Étape 4 — Cas d'usage prod : workload untrusted haute valeur

```bash
kubectl apply -f manifests/02-production-kata.yaml
```

Ce déploiement simule une plateforme **multi-tenant** où des codes utilisateurs s'exécutent avec isolation maximale.

---

## Étape 5 — Kata + Seccomp + SecurityContext

Kata et seccomp/AppArmor sont complémentaires :

```yaml
spec:
  runtimeClassName: kata          # Isolation VM
  securityContext:
    seccompProfile:
      type: RuntimeDefault        # Filtrage syscalls en plus
    runAsNonRoot: true
  containers:
  - securityContext:
      allowPrivilegeEscalation: false
      capabilities:
        drop: ["ALL"]
```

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
