# Lab 02 — Seccomp : Filtrage des Syscalls

> **Durée** : 30-45 min  
> **Objectif** : Comprendre et appliquer des profils seccomp pour bloquer les syscalls dangereux  
> **Ce que ça protège** : mount, ptrace, fork massif, accès /proc hôte

---

## Concept : Seccomp (Secure Computing Mode)

Seccomp est un mécanisme **kernel Linux** qui filtre les appels système (syscalls) qu'un processus peut effectuer. Il utilise des règles **BPF** (Berkeley Packet Filter).

```
                    Application
                        │
                        ▼
                ┌───────────────┐
                │  libc / glibc │
                └───────┬───────┘
                        │  syscall (ex: mount, ptrace)
                        ▼
              ┌─────────────────────┐
              │   SECCOMP FILTER    │◄── Profil JSON/BPF
              │  ┌───────────────┐  │
              │  │ ALLOW / DENY  │  │
              │  └───────────────┘  │
              └──────────┬──────────┘
                         │ (si ALLOW)
                         ▼
              ┌──────────────────────┐
              │     KERNEL LINUX     │
              └──────────────────────┘
```

### Types de modes seccomp

| Mode | Comportement |
|---|---|
| `Unconfined` | Aucun filtrage (défaut sans config) |
| `RuntimeDefault` | Profil par défaut du runtime (containerd/runc) |
| `Localhost` | Profil personnalisé chargé sur le node |

### Profil RuntimeDefault — ce qu'il bloque déjà

Le profil par défaut de containerd/runc bloque notamment :
- `ptrace` (débogage de processus)
- `reboot`, `kexec_load`
- `create_module`, `init_module`
- `mount` (partiellement)

---

## Étape 1 — Observer les syscalls d'un container

### 1.1 Container sans profil seccomp

```bash
kubectl apply -f manifests/01-no-seccomp.yaml
kubectl exec -it no-seccomp-pod -- sh

# Tester des syscalls dangereux
# mount : tenter de monter un filesystem
mount -t tmpfs tmpfs /tmp/test 2>&1  # → probablement autorisé !

# Essayer de tracer un processus
strace -p 1 2>&1 | head -5  # → peut fonctionner selon la config

exit
```

### 1.2 Container avec RuntimeDefault

```bash
kubectl apply -f manifests/02-runtime-default.yaml
kubectl exec -it runtime-default-pod -- sh

# Les mêmes opérations sont maintenant restreintes
mount -t tmpfs tmpfs /tmp/test 2>&1
# → Operation not permitted (EPERM)

strace ls 2>&1 | head -3
# → peut être bloqué selon le profil

exit
```

---

## Étape 2 — Créer un profil seccomp personnalisé

### 2.1 Profil "restrictif" pour une app web

```bash
# Copier le profil sur le node (pour minikube)
minikube cp profiles/web-app-seccomp.json \
  /var/lib/kubelet/seccomp/web-app-seccomp.json

# Pour kind :
docker cp profiles/web-app-seccomp.json \
  sandbox-lab-worker:/var/lib/kubelet/seccomp/web-app-seccomp.json
```

```bash
kubectl apply -f manifests/03-custom-seccomp.yaml
kubectl exec -it custom-seccomp-pod -- sh

# mount est bloqué par notre profil
mount -t tmpfs tmpfs /tmp/test 2>&1
# → Operation not permitted

# Les opérations légitimes fonctionnent
ls /tmp && echo "ls OK"
cat /etc/hostname && echo "cat OK"

exit
```

### 2.2 Vérifier le profil appliqué

```bash
# Via kubectl
kubectl get pod custom-seccomp-pod \
  -o jsonpath='{.spec.securityContext.seccompProfile}' | jq .

# Sur le node (minikube)
minikube ssh "cat /proc/\$(pgrep -f 'sleep 3600' | head -1)/status | grep Seccomp"
# Seccomp: 2 → filtré (0=off, 1=strict, 2=filter)
```

---

## Étape 3 — Générer un profil seccomp automatiquement

Utiliser **seccomp-operator** ou **strace** pour profiler une vraie application :

### 3.1 Via strace (méthode simple)

```bash
# Sur le node, identifier les syscalls utilisés par votre app
kubectl apply -f manifests/04-trace-pod.yaml
kubectl exec -it trace-pod -- sh -c "
  # Simuler l'activité de l'app
  strace -c -f -e trace=all ls /tmp 2>&1 | tail -30
"
```

### 3.2 Convertir en profil seccomp

```bash
# Script utilitaire inclus
./scripts/strace-to-seccomp.sh output_strace.txt > profiles/generated-profile.json
cat profiles/generated-profile.json
```

---

## Étape 4 — Cas réel : bloquer CVE-2022-0492

La CVE-2022-0492 nécessite `mount` et l'accès à `/proc/*/cgroup`.

```bash
# Sans seccomp : l'exploit peut fonctionner
kubectl apply -f manifests/05-cve-without-seccomp.yaml

# Avec seccomp bloquant mount :
kubectl apply -f manifests/06-cve-with-seccomp.yaml
kubectl exec -it cve-protected-pod -- bash

# Tenter l'exploit
mkdir /tmp/cgrp && mount -t cgroup -o memory cgroup /tmp/cgrp 2>&1
# → Operation not permitted ✅ L'exploit est bloqué dès la première étape
```

---

## Profil seccomp expliqué

```json
{
  "defaultAction": "SCMP_ACT_ERRNO",    // Bloquer par défaut
  "syscalls": [
    {
      "names": [                          // Allowlist explicite
        "read", "write", "open", "close",
        "stat", "fstat", "lstat",
        "mmap", "munmap", "brk",
        "rt_sigaction", "rt_sigprocmask",
        "ioctl", "access", "pipe",
        "select", "sched_yield",
        "mremap", "msync", "mincore",
        "madvise", "dup", "dup2",
        "nanosleep", "getitimer", "alarm",
        "getpid", "socket", "connect",
        "accept", "sendto", "recvfrom",
        "shutdown", "bind", "listen",
        "getsockname", "getpeername",
        "socketpair", "setsockopt", "getsockopt",
        "clone", "fork", "vfork",
        "execve", "exit", "wait4",
        "kill", "uname", "fcntl",
        "flock", "fsync", "fdatasync",
        "truncate", "ftruncate",
        "getcwd", "chdir", "rename",
        "mkdir", "rmdir", "creat",
        "link", "unlink", "symlink",
        "readlink", "chmod", "fchmod",
        "chown", "getuid", "getgid",
        "lchown", "umask", "gettimeofday",
        "getrlimit", "getrusage", "sysinfo",
        "times", "getppid", "getpgrp",
        "setsid", "setuid", "setgid",
        "geteuid", "getegid", "setpgid",
        "getgroups", "setresuid", "getresuid",
        "setresgid", "getresgid", "getpgid",
        "getsid", "capget", "capset",
        "rt_sigpending", "rt_sigsuspend",
        "sigaltstack", "mknod",
        "personality", "ustat", "statfs",
        "fstatfs", "sysfs", "getpriority",
        "setpriority", "sched_setparam",
        "sched_getparam", "sched_setscheduler",
        "sched_getscheduler", "sched_get_priority_max",
        "sched_get_priority_min", "sched_rr_get_interval",
        "mlock", "munlock", "mlockall",
        "munlockall", "vhangup", "pivot_root",
        "prctl", "arch_prctl",
        "adjtimex", "setrlimit", "chroot",
        "sync", "acct", "settimeofday",
        "clock_gettime", "clock_getres",
        "clock_nanosleep", "exit_group",
        "epoll_wait", "epoll_ctl", "tgkill",
        "utimes", "mbind", "set_mempolicy",
        "get_mempolicy", "mq_open", "mq_unlink",
        "mq_timedsend", "mq_timedreceive",
        "mq_notify", "mq_getsetattr",
        "waitid", "ioprio_set", "ioprio_get",
        "inotify_init", "inotify_add_watch",
        "inotify_rm_watch", "migrate_pages",
        "openat", "mkdirat", "mknodat",
        "fchownat", "futimesat", "newfstatat",
        "unlinkat", "renameat", "linkat",
        "symlinkat", "readlinkat", "fchmodat",
        "faccessat", "pselect6", "ppoll",
        "unshare", "set_robust_list",
        "get_robust_list", "splice", "tee",
        "sync_file_range", "vmsplice",
        "move_pages", "utimensat",
        "epoll_pwait", "signalfd",
        "timerfd_create", "eventfd",
        "fallocate", "timerfd_settime",
        "timerfd_gettime", "accept4",
        "signalfd4", "eventfd2",
        "epoll_create1", "dup3", "pipe2",
        "inotify_init1", "preadv", "pwritev",
        "rt_tgsigqueueinfo", "perf_event_open",
        "recvmmsg", "fanotify_init",
        "fanotify_mark", "prlimit64",
        "name_to_handle_at", "open_by_handle_at",
        "clock_adjtime", "syncfs", "sendmmsg",
        "setns", "getcpu", "process_vm_readv",
        "process_vm_writev", "sched_setattr",
        "sched_getattr", "renameat2",
        "getrandom", "memfd_create",
        "execveat", "mlock2", "copy_file_range",
        "preadv2", "pwritev2", "statx",
        "io_pgetevents", "rseq"
      ],
      "action": "SCMP_ACT_ALLOW"
    },
    {
      "names": ["mount", "umount", "umount2"],   // Bloquer explicitement mount
      "action": "SCMP_ACT_ERRNO"
    },
    {
      "names": ["ptrace"],                         // Bloquer ptrace
      "action": "SCMP_ACT_ERRNO"
    }
  ]
}
```

---

## Matrice syscalls dangereux → action recommandée

| Syscall | Risque | Action seccomp |
|---|---|---|
| `mount` | Monter FS hôte | `SCMP_ACT_ERRNO` |
| `ptrace` | Attacher à processus hôte | `SCMP_ACT_ERRNO` |
| `kexec_load` | Remplacer le kernel | `SCMP_ACT_ERRNO` |
| `create_module` | Injecter module kernel | `SCMP_ACT_ERRNO` |
| `clone` avec flags NS | Créer nouveaux namespaces | Filtrer avec args |
| `unshare` | Quitter son namespace | `SCMP_ACT_ERRNO` |
| `pivot_root` | Changer le root FS | `SCMP_ACT_ERRNO` |
| `bpf` | Charger des programmes BPF | `SCMP_ACT_ERRNO` |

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
