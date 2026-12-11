# Hurrican — macOS (Universal: Apple Silicon & Intel) Port: Technical Notes

> macOS port by @mmoroca & Brave AI, 2026
> Upstream PR: https://github.com/HurricanGame/Hurrican/pull/96

## Summary

Hurrican was previously only tested on Linux and MinGW/Windows. macOS uses an
OpenGL-over-Metal compatibility layer that enforces **core profile**, which broke
several assumptions in the rendering code.

The macOS build now produces a **Universal Binary (`arm64` + `x86_64`)** targeting
**macOS 11.0 (Big Sur) and newer** with **zero external runtime dependencies**:
- Uses macOS's built-in `OpenGL.framework` (`<OpenGL/gl3.h>`) instead of `libepoxy`
- Links `SDL2`, `SDL2_image` (native macOS `ImageIO` backend), `SDL2_mixer`, and
  `libxmp` statically via `build_macos_deps.sh` (all compiled with `minos 11.0`)
- Uses a Universal Objective-C AppKit launcher (`launcher/main.m`)

## Build

### Self-contained Universal `.app` + `.dmg` (recommended, macOS 11.0+)

Requires only Xcode Command Line Tools and `cmake` (`brew install cmake`):

    git clone --recurse-submodules https://github.com/mmoroca/Hurrican.git
    cd Hurrican/Hurrican
    ./packapp.sh

This automatically downloads and builds universal static `SDL2`, `libxmp`,
`SDL2_image` (ImageIO), and `SDL2_mixer` targeting macOS 11.0+, compiles
Hurrican and the Objective-C launcher as universal binaries, verifies zero
external dependencies and `minos 11.0`, ad-hoc signs `Hurrican.app`, and
generates `Hurrican.dmg`.

### Local development build (Homebrew)

    brew install sdl2 sdl2_image sdl2_mixer cmake
    cd Hurrican/Hurrican
    mkdir build && cd build
    cmake -DCMAKE_BUILD_TYPE=Release -DCMAKE_PREFIX_PATH=/opt/homebrew ..
    cmake --build . --parallel
    cd ..
    ./build/hurrican

## Changes

| # | File | Change | Why |
|---|------|--------|-----|
| 1 | `src/DX8Graphics.cpp` | NULL check for `glGetString(GL_EXTENSIONS)` | Returns NULL on macOS; `strlen(NULL)` → segfault |
| 2 | `src/DX8Graphics.cpp` | Create & bind a VAO after `SDL_GL_CreateContext` | Mandatory in core profile; `glDrawArrays` is a no-op without one |
| 3 | `src/DX8Graphics.cpp` | Upload vertex data to a VBO; use buffer offsets in `glVertexAttribPointer` | Client-side vertex arrays not supported in core profile |
| 4 | `src/SDLPort/cshader.cpp` | `#version 130` → `#version 330` (GL3 path) | macOS only supports 330+; 110/130 are rejected by the Metal backend |
| 5 | `src/SDLPort/cfbo.cpp` | `glActiveTexture(GL_TEXTURE0)` in `CFbo::BindTexture()` | Texture unit was left on `GL_TEXTURE1` from alpha-texture binding; FBO texture bound to wrong unit → black screen |
| 6 | `src/SDLPort/texture.cpp` | `GL_RGBA8` as internal format in `glTexImage2D` | Unsized formats (`GL_RGBA`) not valid as internal format in core profile |
| 7 | `data/shaders/320/shader_render.frag` | `texture2D()` → `texture()` | Renamed in GLSL 330+ |
| 8 | `src/DX8Joystick.cpp` | `SDL_GameControllerGetBindForButton` | Back function mapping interchanged to button B, then button BACK |
| 9 | `src/DX8Joystick.cpp` | `-SDL_JoystickGetAxis(lpDIJoystick, 1)` | bugfix: negate joystick Y-axis as SDL2 uses the opposite Y-axis convention compared to SDL 1.2 |
| 10 | `src/DX8Joystick.cpp` | `deleteButton = bind.value.button` | bugfix: Delete function mapped to button Y fallback was calling backButton instead of deleteButton |

## App Packaging (`packapp.sh` & `build_macos_deps.sh`)

The `packapp.sh` script produces a self-contained Universal `.app` + `.dmg` (macOS 11.0+):

- Compiles static universal (`arm64` + `x86_64`) dependencies (`SDL2`, `libxmp`,
  `SDL2_image` with native `ImageIO`, `SDL2_mixer`) with `MACOS_MIN_VERSION=11.0`
- Links macOS system `OpenGL.framework` directly (no `libepoxy` needed)
- Builds a Universal Objective-C AppKit launcher (`launcher/main.m`) that passes
  `-PD Contents/Resources` so the `.app` bundle stays read-only and signed
- Writes `Game_Log.txt` to `~/Library/Logs/Hurrican/` instead of inside the app bundle
- Generates an `.icns` icon from the game logo and excludes Linux-only files (`PVRTexTool`)
- Ad-hoc code signing (`codesign --force --deep --sign -`)
- Verifies architectures, `minos 11.0`, zero non-system dylibs (`otool -L`), and signature
- Produces `Hurrican.dmg` with an `/Applications` symlink and `README.txt`

## Known Limitations

- **Ad-hoc signed / not notarized**: first launch requires right-click → Open
  (or System Settings → Privacy & Security → Open Anyway on newer macOS).

## Next Steps

| Priority | Task | Notes |
|----------|------|-------|
| High | Monitor PR #96 upstream | Respond to maintainer feedback if requested |
| High | Add `packapp.sh` to repo + CMake `make app` target | Reproducible DMG generation |
| Medium | GitHub Actions CI (`macos-latest`) | Auto-build + DMG artifact on every release |
| Medium | Universal binary (arm64 + x86_64) | Requires Homebrew for both archs (`/opt/homebrew` + `/usr/local`) |
| Medium | Homebrew Cask | `brew install --cask hurrican` — requires upstream merge first |
| Low | Migrate to `SDL_Renderer` API | Eliminates all core-profile issues (VAO, VBO, shader versions); significant refactor |
| Low | Add macOS to README "Supported platforms" | Upstream decision, suggested in PR description |   