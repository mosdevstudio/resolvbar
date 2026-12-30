<p align="center">
  <img src="docs/banner.jpg" width="100%" alt="Resolvbar — Switcher DNS macOS rapide et léger pour la barre des menus" />
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>Français</strong>
  &nbsp;&nbsp;|&nbsp;&nbsp;
  Aperçus : <a href="docs/preview-popover.png">DNS personnalisé</a> · <a href="docs/preview-paused.png">Pause portail captif</a>
</p>

<p align="center">
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" /></a>
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-14.0%2B-000000?logo=apple&logoColor=white" alt="macOS 14+" /></a>
  <a href="#s%C3%A9curit%C3%A9--transparence"><img src="https://img.shields.io/badge/D%C3%A9pendances-0-brightgreen" alt="Zéro dépendance" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/Licence-MIT-blue.svg" alt="Licence MIT" /></a>
  <a href="https://ko-fi.com/mosdevstudio"><img src="https://img.shields.io/badge/Ko--fi-Soutenir-FF5E5B?logo=ko-fi&logoColor=white" alt="Ko-fi" /></a>
</p>

---

**Resolvbar** est un switcher DNS macOS rapide et léger pour la barre des menus. Basculez entre vos profils DNS personnalisés et le mode Automatique (DHCP) en un clic, mettez votre DNS en pause pour les portails captifs Wi-Fi (hôtels, trains, cafés), mesurez la latence de vos serveurs et videz le cache DNS macOS — sans jamais ouvrir les Réglages Système. App native macOS 14+ en Swift 6 & SwiftUI, **zéro dépendance externe**.

## Installation

### Homebrew

```bash
brew tap mosdevstudio/resolvbar https://github.com/mosdevstudio/resolvbar
brew install --cask resolvbar
```

### Téléchargement manuel

1. Téléchargez `Resolvbar.dmg` depuis la dernière [Release](../../releases/latest).
2. Ouvrez le `.dmg` et glissez **Resolvbar.app** dans **Applications**.
3. Au premier lancement (build non notarisé sans certificat Apple Developer payant), ouvrez *Réglages Système → Confidentialité et sécurité → Ouvrir quand même*, ou exécutez :
   ```bash
   xattr -dr com.apple.quarantine /Applications/Resolvbar.app
   ```

### Activer le mode 0 mot de passe (optionnel, gratuit)

Avec un certificat **Apple Development** gratuit (*Xcode → Settings → Accounts → Manage Certificates*) :

```bash
codesign --force --options runtime --sign "Apple Development" \
  --identifier "com.resolvbar.helper" \
  /Applications/Resolvbar.app/Contents/MacOS/ResolvbarHelper

codesign --force --options runtime --sign "Apple Development" \
  --identifier "com.resolvbar.app" \
  /Applications/Resolvbar.app
```

Ouvrez ensuite **Resolvbar → Réglages → Security → Install / Enable Helper**.

## Aperçus

<table>
  <tr>
    <td><img src="docs/preview-popover.png" alt="Resolvbar avec DNS personnalisé et latence" /></td>
    <td><img src="docs/preview-paused.png" alt="Resolvbar en mode Pause portail captif" /></td>
  </tr>
  <tr>
    <td align="center"><sub>DNS personnalisé actif avec latence en direct</sub></td>
    <td align="center"><sub>Pause portail captif (reprise auto après 5 min)</sub></td>
  </tr>
</table>

## Empreinte & performance native

Construit uniquement avec les frameworks système Apple (Swift 6, SwiftUI, `SystemConfiguration`) — sans Electron, sans navigateur embarqué, sans polling en arrière-plan.

| Métrique | Resolvbar |
| --- | --- |
| **Téléchargement (`.dmg`)** | **~1,1 Mo** |
| **Espace disque (`.app`)** | **2,7 Mo** (`Resolvbar` 2,1 Mo + helper 184 Ko) |
| **Mémoire (`phys_footprint`)** | **~16 Mo** |
| **CPU au repos** | **0,0 %** (piloté par événements `SCDynamicStore`) |
| **Dépendances tierces** | **0** |
| **Télémétrie / Analytics** | **Aucune** |

## Fonctionnalités

- **Changement de DNS en 1 clic** — Basculez entre Automatique (DHCP), les profils par défaut (**Cloudflare**, **Quad9**, **AdGuard DNS**, **Google Public DNS**) et vos profils personnalisés IPv4/IPv6 + Search Domains illimités.
- **Catalogue de presets dans les Réglages** — Ajoutez en un clic des résolveurs publics fiables (**Cloudflare Security & Family**, **Mullvad DNS & Adblock**, **Control D**, **NextDNS**, **OpenDNS & FamilyShield**, **AdGuard Family**, **CleanBrowsing**) filtrables par Confidentialité, Anti-pub, Sécurité ou Famille — sans surcharger le menu principal.
- **Règles par Wi-Fi (Auto-switch par SSID, 100 % opt-in)** — Associez un profil DNS à chaque réseau Wi-Fi (ex. *Maison → Pi-hole*, *Bureau → DNS interne*, *Partout ailleurs → Cloudflare*). La permission Localisation n'est demandée que si vous activez l'option dans les Réglages, uniquement pour lire le SSID localement.
- **Détection de DNS bloqué / portail captif** — Détecte automatiquement lorsqu'un Wi-Fi bloque le port 53 ou intercepte le DNS et propose **DNS injoignable — Pause 5 min** en 1 clic.
- **Pause portail captif (5 min)** — Repasse temporairement en DHCP avec un compte à rebours (`+5m` / `Reprendre`) et réactive automatiquement votre DNS personnalisé à la fin.
- **Multi-interfaces & mode « Tout »** — Détecte automatiquement l'interface principale (Wi-Fi, Ethernet, USB LAN) via `SCDynamicStore`, permet de cibler une interface ou **toutes les interfaces actives**, avec tooltip détaillé au survol de l'icône.
- **Helper privilégié sans mot de passe (`SMAppService` + XPC)** — Changement instantané sans prompt une fois signé, avec fallback natif `SCPreferencesCreateWithAuthorization` (Touch ID / Admin) lorsque l'app n'est pas signée.
- **Test de vitesse IPv4 + fallback IPv6** — Mesure la latence UDP réelle (ms) en parallèle, bascule automatiquement sur l'IPv6 si l'IPv4 timeout, et propose d'activer le plus rapide en 1 clic.
- **Flush du cache DNS & sauvegarde atomique** — Vide immédiatement le cache DNS macOS et sauvegarde votre configuration initiale localement (`0600`).
- **Vérification des mises à jour** — Vérification read-only sur GitHub Releases dans *Réglages → À propos* (à la demande ou optionnelle au lancement).

## Sécurité & transparence

Resolvbar est conçu pour être **auditable en moins de 2 minutes** :

1. **Helper root minuscule (~125 lignes)** : [`Sources/ResolvbarHelper/main.swift`](Sources/ResolvbarHelper/main.swift)
2. **Zéro exécution shell** : aucun appel à `/bin/sh`, `osascript` ou `networksetup`. Toutes les modifications passent directement par l'API native `SystemConfiguration` (`SCPreferences`) après validation POSIX `inet_pton`.
3. **Helper 100 % stateless** : aucune écriture disque en root. Les profils et backups restent dans `~/Library/Application Support/Resolvbar/` (`0600`).
4. **Vérification cryptographique XPC bidirectionnelle** via `NSXPCConnection.setCodeSigningRequirement` verrouillée sur le même Team ID Apple.
5. **Zéro dépendance tierce, zéro télémétrie**, désinstallation du helper en 1 clic.

Voir [`SECURITY.md`](SECURITY.md) pour le modèle de menace complet.

## Compiler depuis les sources

Prérequis : macOS 14+, Xcode 16+ / Swift 6.

```bash
git clone https://github.com/mosdevstudio/resolvbar.git
cd resolvbar

# Tests unitaires + Thread Sanitizer
swift test
swift test --sanitize=thread

# Compiler Resolvbar.app (+ .dmg et .sha256)
./scripts/build.sh --dmg
open build/Resolvbar.app
```

## Confidentialité

Aucune télémétrie ni collecte de données. Tous vos réglages, profils et sauvegardes restent localement dans `~/Library/Application Support/Resolvbar/` (`0600`). Les seuls paquets réseau émis sont les requêtes UDP DNS déclenchées manuellement quand vous cliquez sur **Speed**.

## Retours & bugs

Un bug ou une idée d'amélioration ? Ouvrez une issue sur [GitHub Issues](https://github.com/mosdevstudio/resolvbar/issues/new/choose).

## Soutien

Resolvbar est gratuit et open source. Si l'app vous est utile au quotidien, vous pouvez soutenir son développement sur [Ko-fi](https://ko-fi.com/mosdevstudio).

## Licence

MIT — voir [LICENSE](LICENSE) et [CHANGELOG.md](CHANGELOG.md).
