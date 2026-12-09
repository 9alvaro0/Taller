# Configuración del repo para colaborar — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Cambio posterior: sin CI.** La Task 1 se hizo y se retiró el mismo día por decisión de Mario
> (ver la nota al principio del diseño). De la Task 2 no quedan Dependabot ni el badge; de la
> Task 3, el ruleset va sin checks obligatorios.

**Goal:** Que cada PR a `MarioB03/Taller` pase tests y compilación sola, que `main` esté protegida con bypass para Mario, y que el repo tenga plantillas, guía de contribución y metadatos.

**Architecture:** Ficheros de configuración bajo `.github/` más `CONTRIBUTING.md` y un retoque al README, todo en la rama `chore/repo-config`. Los ajustes de GitHub se aplican con `gh` después de que el CI haya corrido en verde.

**Tech Stack:** GitHub Actions (runner `macos-26`), XcodeGen, `xcodebuild`, SwiftPM, `gh`.

**Spec:** `docs/superpowers/specs/2026-12-09-repo-config-design.md`

## Global Constraints

- Todo el texto en español.
- Sin licencia, sin linter, sin firma en CI, sin releases.
- Commits sin trailer de autoría de IA.
- Nombres de los jobs del CI: `test` y `build` (el ruleset los referencia tal cual).
- Ningún ajuste de GitHub se aplica sin enseñar antes la lista exacta a Mario.

## Review Focus

- PR desde un fork: el workflow debe correr con `pull_request` (no `pull_request_target`) y permisos `contents: read`.
- Runner sin XcodeGen: el job `build` lo instala antes de generar el proyecto.
- Push directo de Mario a `main` con el ruleset activo: debe pasar por el bypass de administrador.
- PR que solo toca documentación: los checks obligatorios deben ejecutarse igualmente (sin filtros `paths`), o la PR no se podría mergear.
- Dos pushes seguidos a la misma PR: la ejecución antigua se cancela.

---

### Task 1: CI

**Files:**
- Create: `.github/workflows/ci.yml`

- [ ] **Step 1:** Escribir el workflow `CI`: disparadores `pull_request` y `push` a `main`; `permissions: contents: read`; `concurrency` por `github.workflow` + `github.ref` con `cancel-in-progress` solo en PRs; job `test` (`swift test --package-path Packages/TallerCore`) y job `build` (`brew install xcodegen`, `xcodegen generate`, `xcodebuild -project Taller.xcodeproj -scheme Taller -configuration Debug build`), ambos en `macos-26`, sin filtros `paths`.
- [ ] **Step 2:** Verificar en local: `swift test --package-path Packages/TallerCore` pasa y `xcodegen generate && xcodebuild … build` termina con `BUILD SUCCEEDED`.
- [ ] **Step 3:** Commit `ci: tests de TallerCore y compilación de la app en cada PR`.

### Task 2: Plantillas y guía

**Files:**
- Create: `.github/pull_request_template.md`, `.github/ISSUE_TEMPLATE/bug.yml`, `.github/ISSUE_TEMPLATE/propuesta.yml`, `.github/ISSUE_TEMPLATE/config.yml`, `.github/CODEOWNERS`, `.github/dependabot.yml`, `CONTRIBUTING.md`
- Modify: `README.md` (badge bajo el título, sección "Contribuir" al final)

- [ ] **Step 1:** Plantilla de PR con secciones Por qué / Cambio / Verificación y casillas: tests de `TallerCore`, compila, lista manual pasada o qué falta.
- [ ] **Step 2:** Formularios de issue (`bug.yml` con etiqueta `bug`, `propuesta.yml` con `enhancement`) y `config.yml` con `blank_issues_enabled: false`.
- [ ] **Step 3:** `CODEOWNERS` (`* @MarioB03`) y `dependabot.yml` (`github-actions`, semanal).
- [ ] **Step 4:** `CONTRIBUTING.md`: requisitos, compilar, tests, lógica en `TallerCore` con tests y UI en `Taller/`, commits `feat:`/`fix:`/`docs:`/`test:`/`ci:`, flujo fork → rama → PR, lista de comprobación manual.
- [ ] **Step 5:** README: badge de CI y sección "Contribuir".
- [ ] **Step 6:** Validar que los YAML parsean (`ruby -ryaml`). Commit `docs: plantillas de PR e issues, guía de contribución y CODEOWNERS`.

### Task 3: Publicar y ajustes de GitHub

- [ ] **Step 1:** Con el OK de Mario, push de `chore/repo-config` y abrir PR; comprobar que `test` y `build` salen en verde.
- [ ] **Step 2:** Enseñar a Mario la lista exacta de ajustes y, con su OK, aplicarlos con `gh`: descripción, topics, `delete_branch_on_merge`, `allow_update_branch`, Projects desactivado.
- [ ] **Step 3:** Crear el ruleset de `main` (sin force-push, sin borrado, checks `test` y `build` obligatorios, bypass para el rol de administrador) y comprobarlo con `gh api repos/MarioB03/Taller/rulesets`.
