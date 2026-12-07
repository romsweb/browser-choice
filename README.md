# Browser Choice

App Mac native (Swift) : à chaque clic sur un lien, choisissez **le navigateur et le profil** qui l’ouvre.
*Native macOS app: pick the browser **and the profile** for every link you click. English below.*

Browser Choice se déclare comme navigateur par défaut. Quand un lien arrive, une fenêtre « Ouvrir ce lien avec… » liste vos navigateurs et leurs profils (Chrome, Brave, Edge, Comet, Arc, Vivaldi, Chromium, Firefox, Zen, Safari).

## Fonctions

- Profils détectés automatiquement, avec le nom et l’e-mail du compte.
- Touches `1`–`9`, flèches + `Entrée`, `Échap` pour fermer.
- Règles par site (« facebook.com → tel profil ») : case « Toujours pour … » ou touche `R`.
- `⌥ Option` + clic : affiche le choix même si une règle existe.
- Réglages : ordre par glisser-déposer, profils affichés, position de la fenêtre, action par défaut.
- Interface en français ou en anglais selon la langue du Mac.

## Sécurité et vie privée

Ce que l’app fait, et rien d’autre :

| | |
|---|---|
| **Réseau** | Aucun accès réseau. Le code n’utilise aucune API réseau. |
| **Lecture** | `Local State` des navigateurs Chromium et `profiles.ini` de Firefox, dans `~/Library/Application Support/`, pour lister les profils. Lecture seule. |
| **Écriture** | Uniquement `~/Library/Application Support/BrowserChoice/config.json` (vos réglages). |
| **Ouverture des liens** | `/usr/bin/open` avec des arguments séparés (pas de shell), ou `NSWorkspace` pour Safari. |
| **Télémétrie** | Aucune. |

**Pourquoi « Accès complet au disque » ?** macOS protège les dossiers de données des autres apps. Sans cet accès, l’app ne peut pas lire la liste des profils. Cette autorisation est large : si votre politique de sécurité l’interdit, **ne l’accordez pas**. L’app marche quand même, mais chaque navigateur apparaît sans ses profils.

**Pourquoi « Ouvrir quand même » ?** L’app n’est pas signée par Apple (pas de compte Apple Developer, pas de notarisation). Pour éviter cette exception Gatekeeper, compilez l’app vous-même depuis ce code (voir plus bas) : une app compilée sur votre Mac n’est pas mise en quarantaine.

Tout le code tient dans un seul fichier : [`Sources/main.swift`](Sources/main.swift).

## Compiler depuis le code

Prérequis : macOS 14 ou plus, et les outils de développement Apple (`xcode-select --install`).

```bash
git clone https://github.com/romsweb/browser-choice.git
cd browser-choice
./build.sh
```

L’app est installée dans `~/Applications/Browser Choice.app`.

**Signature.** `build.sh` signe l’app avec un certificat nommé `Browser Choice Local Signing` s’il existe dans votre trousseau. Sinon, il fait une signature locale simple (« ad hoc »). Avec la signature ad hoc, macOS oublie l’accès complet au disque à chaque nouvelle compilation. Pour garder l’accès, créez un certificat de signature de code avec ce nom (Trousseaux d’accès › Assistant de certification).

**DMG.** `./make_dmg.sh` crée `Browser Choice.dmg`, avec l’app, un raccourci Applications et le mode d’emploi [`Packaging/Lisez-moi.txt`](Packaging/Lisez-moi.txt).

## Installer depuis le DMG

Voir [`Packaging/Lisez-moi.txt`](Packaging/Lisez-moi.txt) : installation, réglages macOS, utilisation, désinstallation.

## Fichiers

| Fichier | Rôle |
|---|---|
| `Sources/main.swift` | Tout le code de l’app |
| `Info.plist` | Déclare l’app comme navigateur (liens http/https) |
| `build.sh` | Compile, signe, installe |
| `make_dmg.sh` | Crée le DMG |
| `Tools/make_icon.swift` | Dessine l’icône |
| `Packaging/Lisez-moi.txt` | Mode d’emploi du DMG |

---

## English

Browser Choice registers as your default browser. When you click a link, an "Open this link with…" window lists your browsers and their profiles. Press `1`–`9` or click. Add per-site rules, hold `⌥` to always see the window, reorder and hide profiles in Settings.

**Security & privacy:** no network access, no telemetry. It reads only the Chromium `Local State` and Firefox `profiles.ini` files (read-only) and writes only its own `config.json`. Full Disk Access is needed only to read the profile lists; without it, the app still works but shows each browser without its profiles. The app is not notarized: build it from source (`./build.sh`) to avoid the Gatekeeper exception.

**Build:** macOS 14+, Apple command line tools, then `./build.sh`.

## Licence

MIT. Voir [`LICENSE`](LICENSE).
