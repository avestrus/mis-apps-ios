# mis-apps-ios

Apps de iOS en Swift, compiladas en los Macs de GitHub Actions (no hace falta un Mac).

- Cada app vive en `apps/<Nombre>/`, con un `project.yml` de [XcodeGen](https://github.com/yonaskolb/XcodeGen) y su código en `Sources/`. El nombre de la carpeta, del proyecto y del target debe ser el mismo.
- Al subir cambios a `main` se compilan las apps modificadas. También se puede lanzar a mano desde **Actions → Compilar IPA → Run workflow**.
- La IPA (sin firmar) se publica en **Releases**, en `<Nombre>-latest`. Se compila en `macos-26`, salvo que `apps/<Nombre>/runner` diga `xcode-27`, que además permite capturas en el simulador de iPhone Duo (`screenshots.txt`).
- La IPA se instala con SideStore, que la firma, o se importa en LiveContainer.
