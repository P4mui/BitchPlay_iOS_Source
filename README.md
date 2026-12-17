# BitchPlay iOS

Projet SwiftUI pour iPhone et iPad sous iOS 26 ou version ultérieure. Les sources du moteur audio Kotlin et du pont Rust sont incluses. Les deux XCFrameworks sont à construire localement. Basé sur le travail de Bitchord pour le backend : https://github.com/kushagrasinghx/BitChord

## Compilation pour iPhone et iPad

La compilation sur macOS nécessite Xcode avec le SDK iOS, un JDK compatible avec Gradle, Rust avec Cargo et rustup, et le compilateur Protobuf `protoc`. Depuis le dossier qui contient `BitchPlay.xcodeproj`, exécuter les commandes suivantes dans un terminal. Les répertoires de sortie des XCFrameworks doivent être absents au premier lancement.

```sh
(
  set -eu
  cd AudioCore
  sh gradlew linkReleaseFrameworkIosArm64
  xcodebuild -create-xcframework \
    -framework "$PWD/build/bin/iosArm64/releaseFramework/BitchPlayAudioCore.framework" \
    -output "$PWD/BitchPlayAudioCore.xcframework"
)
```

```sh
(
  set -eu
  cd SabrBridge
  rustup target add aarch64-apple-ios
  export CARGO_TARGET_DIR="$PWD/target"
  cargo build --locked --release --target aarch64-apple-ios
  mkdir -p target/Headers
  cp ../BitchPlay/Support/SabrBridge.h target/Headers/
  xcodebuild -create-xcframework \
    -library "$PWD/target/aarch64-apple-ios/release/libbitchplay_sabr.a" \
    -headers "$PWD/target/Headers" \
    -output "$PWD/BitchPlaySabr.xcframework"
)
```

La commande suivante compile l’application depuis la racine du projet.

```sh
xcodebuild -project BitchPlay.xcodeproj -scheme BitchPlay \
  -configuration Release -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
```

Le script `python3 Tools/build_unsigned_ipa.py` produit une archive .IPA dans `Builds/` et actualise le numéro de build.

## Services

WebPoTokenMinter utilise les paramètres `requestKey` et `apiKey`. Sans ces valeurs, certaines demandes de lecture peuvent échouer. La récupération des paroles Musixmatch dépend de la disponibilité de sa configuration distante.

## Tests

Deux variables d’environnement permettent de choisir les données de test dans le schéma Xcode.

- `BITCHPLAY_TEST_LIBRARY_FILE` indique le chemin du fichier utilisé pour les tests d’import de grandes bibliothèques.
- `BITCHPLAY_TEST_PLAYLIST_ID` désigne la playlist utilisée pour mesurer la latence de lecture.

## Licence

Voir [LICENSE](LICENSE) pour la licence de BitChord.
