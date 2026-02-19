# Annexe — Comparatif Complet des Solutions de Sandboxing

## Tableau de décision

```
Mon workload est...
│
├─ Un container standard avec app web/API ?
│   └─ Minimum recommandé :
│      ✅ SecurityContext (runAsNonRoot, readOnly, caps drop ALL)
│      ✅ Seccomp RuntimeDefault
│      ✅ AppArmor (si profil disponible)
│
├─ Une app multi-tenant (code client exécuté) ?
│   └─ Recommandé :
│      ✅ Tout ce qui précède
│      ✅ gVisor (runtimeClassName: gvisor)
│
├─ Un workload hautement sensible / compliance stricte ?
│   └─ Recommandé :
│      ✅ Tout ce qui précède
│      ✅ Kata Containers (VM dédiée)
│
└─ Une base de données / app I/O intensive ?
    └─ Recommandé :
       ✅ SecurityContext hardened
       ✅ Seccomp + AppArmor
       ⚠️  Éviter gVisor (overhead I/O)
       ⚠️  Kata si compliance requiert isolation VM
```

## Matrice de protection

| Attaque | SecurityContext | Seccomp | AppArmor | gVisor | Kata |
|---|:---:|:---:|:---:|:---:|:---:|
| Container root → accès hôte | ⚠️ Partiel | ✅ | ✅ | ✅✅ | ✅✅ |
| CVE-2022-0492 (cgroup escape) | ❌ | ✅ (mount) | ✅ | ✅✅ | ✅✅ |
| CVE-2019-5736 (runc overwrite) | ❌ | ⚠️ | ⚠️ | ✅✅ | ✅✅ |
| nsenter → processus hôte | ⚠️ | ✅ | ✅ | ✅✅ | ✅✅ |
| Fuite kernel 0-day | ❌ | ❌ | ❌ | ✅ | ✅✅ |
| Accès fichiers hôte | ✅ (readOnly) | ✅ | ✅✅ | ✅✅ | ✅✅ |
| Escalade capabilities | ✅ (caps drop) | ✅ | ✅ | ✅✅ | ✅✅ |

**Légende**: ❌ Pas de protection | ⚠️ Partielle | ✅ Bonne | ✅✅ Excellente

## Overhead comparatif

| Solution | CPU overhead | I/O overhead | Boot time | Complexité |
|---|---|---|---|---|
| SecurityContext | 0% | 0% | 0ms | Faible |
| Seccomp | ~1% | 0% | 0ms | Faible |
| AppArmor | ~1-3% | ~1% | 0ms | Moyenne |
| gVisor | ~10-20% | ~20-50% | ~50ms | Moyenne |
| Kata (QEMU) | ~5-10% | ~5% | ~300-500ms | Élevée |
| Kata (Firecracker) | ~3-5% | ~3% | ~100-200ms | Élevée |

## Ressources pour aller plus loin

- [gVisor documentation](https://gvisor.dev/docs/)
- [Kata Containers](https://katacontainers.io/)
- [Seccomp in Kubernetes](https://kubernetes.io/docs/tutorials/security/seccomp/)
- [AppArmor in Kubernetes](https://kubernetes.io/docs/tutorials/security/apparmor/)
- [CKS Exam Curriculum](https://github.com/cncf/curriculum/blob/master/CKS_Curriculum_v1.29.pdf)
- [NVD CVE-2022-0492](https://nvd.nist.gov/vuln/detail/CVE-2022-0492)
- [NVD CVE-2019-5736](https://nvd.nist.gov/vuln/detail/CVE-2019-5736)
