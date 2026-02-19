# 🛡️ CKS — Container Sandboxing : Guide Complet & Reproductible

> **Audience** : Ingénieurs DevSecOps, équipes SRE, candidats CKS  
> **Niveau** : Intermédiaire → Avancé  
> **Pré-requis** : Docker, kubectl, bases Linux

---

## 📚 Table des matières

1. [Concept & Problématique](#1-concept--problématique)
2. [Pourquoi les containers ne sont PAS des VMs](#2-pourquoi-les-containers-ne-sont-pas-des-vms)
3. [Vecteurs d'attaque Host ↔ Container](#3-vecteurs-dattaque-host--container)
4. [Layers de sandboxing disponibles](#4-layers-de-sandboxing-disponibles)
5. [Labs graduels](#5-labs-graduels)
6. [Structure du repo & CI/CD](#6-structure-du-repo--cicd)
7. [Cheat sheet CKS](#7-cheat-sheet-cks)

---

## 1. Concept & Problématique

### Qu'est-ce que le Sandboxing ?

Un **sandbox** (bac à sable) est un mécanisme d'**isolation** qui restreint ce qu'un processus peut faire sur le système hôte. Dans le monde Kubernetes, sandboxer un container signifie **limiter sa surface d'attaque** vis-à-vis :

- du **kernel Linux** partagé
- du **filesystem** de l'hôte
- du **réseau**
- des autres **containers**

```
┌─────────────────────────────────────────────────────┐
│                    NODE HOST                         │
│  ┌─────────────────────────────────────────────┐    │
│  │              KERNEL LINUX                   │    │
│  │  (syscalls, namespaces, cgroups, eBPF...)   │    │
│  └──────┬──────────────────────────┬───────────┘    │
│         │                          │                 │
│  ┌──────▼──────┐          ┌────────▼──────┐         │
│  │  Container A │          │  Container B  │         │
│  │  (app web)   │          │  (base de     │         │
│  │              │          │   données)    │         │
│  └─────────────┘          └───────────────┘         │
└─────────────────────────────────────────────────────┘
```

> ⚠️ **Le problème fondamental** : les containers partagent le même kernel que l'hôte. Une faille dans le kernel = compromission de TOUS les containers + l'hôte.

### La différence container vs VM

| Critère | Container | VM |
|---|---|---|
| Isolation kernel | ❌ Partagé | ✅ Kernel dédié |
| Démarrage | ~ms | ~sec/min |
| Overhead | Très faible | Modéré/élevé |
| Surface d'attaque kernel | Large | Réduite |
| Sandboxing natif | Limité | Natif |

---

## 2. Pourquoi les containers ne sont PAS des VMs

Les containers reposent sur **3 primitives Linux** :

### Namespaces (isolation logique)
Chaque container a sa propre vue de :
- `pid` — ses propres processus
- `net` — son interface réseau
- `mnt` — son arborescence fichiers
- `uts` — son hostname
- `ipc` — sa mémoire partagée
- `user` — ses UIDs/GIDs

### Cgroups (limitation de ressources)
- CPU, RAM, I/O limités par container

### Seccomp / AppArmor / SELinux (filtrage)
- Restriction des appels système (syscalls)
- Politiques d'accès MAC (Mandatory Access Control)

```
Container = Namespaces + Cgroups + (optionnel: Seccomp/AppArmor)
           ≠ Isolation complète du kernel
```

---

## 3. Vecteurs d'attaque Host ↔ Container

### 3.1 Escape via syscall dangereux
Le kernel expose ~300+ syscalls. Un container non sandboxé peut appeler :
- `mount()` → monter /proc de l'hôte
- `ptrace()` → attacher à un processus hôte
- `clone()` → créer des namespaces arbitraires
- `keyctl()` → accéder aux clés kernel

### 3.2 CVE réelles documentées

| CVE | Description | Mécanisme |
|---|---|---|
| **CVE-2019-5736** | runc overwrite → root sur l'hôte | Remplacement du binaire runc depuis un container |
| **CVE-2022-0492** | Escape via cgroup v1 release_agent | mount + écriture dans notify_on_release |
| **CVE-2019-14271** | Docker cp → code exec hôte | Race condition dans nsswitch |
| **CVE-2020-15257** | Containerd socket accessible | Privileged container → host exec |

### 3.3 Démonstration : container "privilegié" vs hôte

> Voir [Lab 01 — Sans sandbox](./labs/01-no-sandbox/README.md)

---

## 4. Layers de sandboxing disponibles

```
┌──────────────────────────────────────────────────────────────┐
│                    KUBERNETES POD                             │
│                                                              │
│  Layer 4: RuntimeClass (gVisor / Kata Containers)           │
│  ┌──────────────────────────────────────────────────────┐   │
│  │  Layer 3: AppArmor / SELinux (MAC profiles)          │   │
│  │  ┌────────────────────────────────────────────────┐  │   │
│  │  │  Layer 2: Seccomp (filtrage syscalls)          │  │   │
│  │  │  ┌──────────────────────────────────────────┐  │  │   │
│  │  │  │  Layer 1: SecurityContext (runAsNonRoot, │  │  │   │
│  │  │  │  readOnlyRootFilesystem, capabilities)   │  │  │   │
│  │  │  └──────────────────────────────────────────┘  │  │   │
│  │  └────────────────────────────────────────────────┘  │   │
│  └──────────────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────────────┘
```

| Layer | Outil | Granularité | Overhead |
|---|---|---|---|
| SecurityContext | K8s natif | Container | Aucun |
| Seccomp | Kernel | Syscall | ~1% |
| AppArmor | Kernel | File/network/cap | ~1-3% |
| gVisor (runsc) | Google | Kernel complet | ~10-20% |
| Kata Containers | OpenStack | VM légère | ~50-100ms boot |

---

## 5. Labs graduels

| Lab | Titre | Concept clé |
|---|---|---|
| [01](./labs/01-no-sandbox/) | Sans sandbox — attack surface | Comprendre les risques |
| [02](./labs/02-seccomp/) | Seccomp profiles | Filtrer les syscalls |
| [03](./labs/03-apparmor/) | AppArmor profiles | MAC sur fichiers/réseau |
| [04](./labs/04-gvisor/) | gVisor (RuntimeClass) | Kernel virtuel |
| [05](./labs/05-kata/) | Kata Containers | VM légère |

Chaque lab contient :
- `README.md` — Explication + commandes step-by-step
- `manifests/` — YAMLs Kubernetes
- `profiles/` — Profils seccomp/AppArmor
- `test.sh` — Script de validation automatique

---

## 6. Structure du repo & CI/CD

```
cks-sandboxing/
├── README.md
├── labs/
│   ├── 01-no-sandbox/
│   ├── 02-seccomp/
│   ├── 03-apparmor/
│   ├── 04-gvisor/
│   └── 05-kata/
├── ci/
│   └── validate.sh
└── .github/
    └── workflows/
        ├── lint.yml        # branch: main, feat/*
        ├── lab-validate.yml # branch: main
        └── cks-exam-sim.yml # branch: exam-sim
```

### Branches Git

| Branche | Usage |
|---|---|
| `main` | Labs validés, CI complète |
| `feat/lab-XX` | Développement d'un lab |
| `exam-sim` | Simulation examen CKS chronomètre |
| `solutions` | Corrections complètes |

---

## 7. Cheat sheet CKS

### Seccomp
```bash
# Vérifier le profil seccomp d'un pod
kubectl get pod <pod> -o jsonpath='{.spec.securityContext.seccompProfile}'

# Profil par défaut depuis K8s 1.27
securityContext:
  seccompProfile:
    type: RuntimeDefault
```

### AppArmor
```bash
# Voir les profils chargés
aa-status

# Appliquer depuis K8s 1.30+ (natif)
securityContext:
  appArmorProfile:
    type: Localhost
    localhostProfile: my-profile
```

### gVisor
```bash
# Créer une RuntimeClass
kubectl apply -f - <<EOF
apiVersion: node.k8s.io/v1
kind: RuntimeClass
metadata:
  name: gvisor
handler: runsc
EOF

# Utiliser dans un pod
spec:
  runtimeClassName: gvisor
```
