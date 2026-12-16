# TP — Services Réseaux Avancés

Dépôt des travaux pratiques du module **Services Réseaux Avancés**, L3 GLSIB, DGI / ESP —
année académique 2026-2027.

Chaque TP porte sur un service d'accès ou d'administration à distance : prise de contrôle d'un
poste, ouverture d'un canal sécurisé, distribution automatique d'adresses. Pour chacun, on
trouve ici la procédure suivie, les commandes exactes, les captures d'écran de chaque étape et
les incidents rencontrés avec leur résolution.

---

## Comment ce dépôt est organisé

**Un TP = une branche.** La branche `main` que vous lisez ne contient que cette page d'index :
elle ne porte aucun TP. Chaque travail pratique vit sur sa propre branche, avec son rapport et
ses captures.

Ce choix tient à la nature des TP : ils sont indépendants les uns des autres et n'ont aucune
raison d'être fusionnés entre eux. Chaque branche reste donc autonome, et aucune *pull
request* n'est ouverte entre elles.

**Structure identique sur chaque branche :**

```
.
├── README.md      ← le rapport complet du TP
└── captures/      ← les copies d'écran, rangées par partie
    ├── 01-.../
    ├── 02-.../
    └── ...
```

Le `README.md` d'une branche est le rapport lui-même : il se lit directement sur GitHub,
captures affichées en place. Aucun téléchargement n'est nécessaire pour le consulter.

---

## Les TP

| N° | Travail pratique | Contenu | Accès |
|:--:|------------------|---------|-------|
| 1 | **SSH** | Installation du serveur, connexion client, authentification par clés, tunnel | [Ouvrir la branche `Tp_ssh`](../../tree/Tp_ssh) |
| 2 | **RDP** | Serveur Windows, clients `mstsc` et Remmina, accès sous VirtualBox | [Ouvrir la branche `Tp_rdp`](../../tree/Tp_rdp) |
| 3 | **VNC** | Serveur TigerVNC, bureau XFCE, client RealVNC, sécurisation par tunnel SSH | [Ouvrir la branche `Tp_vnc`](../../tree/Tp_vnc) |
| 4 | **noVNC** | Accès au bureau depuis un navigateur, Websockify, tunnel SSH | [Ouvrir la branche `tp_novnc`](../../tree/tp_novnc) |
| 5 | **Kea DHCP** | Subnet et réservation MAC, cycle DORA, backend MySQL, API REST | [Ouvrir la branche `tp_keaDhcp`](../../tree/tp_keaDhcp) |
| 6 | **DNS** | BIND9 : cache, zones directe et inverse, intégration Kea, serveur secondaire, sécurisation | [Ouvrir la branche `tp_dns`](../../tree/tp_dns) |

> Les liens ci-dessus sont relatifs : ils continuent de fonctionner si le dépôt est renommé ou
> transféré.

---

## Consulter un TP

**Depuis le navigateur.** Cliquez sur le lien de la branche dans le tableau, ou utilisez le
menu déroulant des branches en haut à gauche de la page du dépôt.

**En local.** Pour récupérer un seul TP :

```bash
git clone --branch Tp_vnc https://github.com/Aziz-sensei/TP_servicesrx.git
```

Pour récupérer le dépôt entier et passer d'un TP à l'autre :

```bash
git clone https://github.com/Aziz-sensei/TP_servicesrx.git
cd TP_servicesrx
git branch -r          # lister les TP disponibles
git checkout Tp_vnc    # ouvrir celui qu'on veut consulter
```

---

## Conventions suivies

- Les captures sont numérotées dans l'ordre de la manipulation et nommées d'après ce qu'elles
  montrent, afin de rester lisibles hors du rapport.
- Les commandes sont reproduites telles qu'elles ont été saisies, en blocs de code.
- Les incidents rencontrés sont conservés dans les rapports, avec leur cause et leur
  résolution : ils font partie du travail au même titre que les étapes réussies.
- Les adresses IP, noms d'hôtes et identifiants sont ceux de l'environnement de TP.

---

## Auteurs

Dépôt conçu et réalisé par **Abdoul Aziz Diop** et **Aïssata Mbaye**, étudiants en **L3 GLSIB**
au Département Génie Informatique de l'École Supérieure Polytechnique, dans le cadre du module
**Services Réseaux Avancés** — année académique **2026-2027**.
