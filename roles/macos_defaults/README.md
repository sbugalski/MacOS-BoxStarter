# Rola macos_defaults (szkielet)

Status: brak logiki, tylko kontrakt.

## Plan
- [ ] `macos_defaults_settings`: lista `{domain, key, type, value}` stosowana przez `community.general.osx_defaults`
- [ ] Ustawienia systemowe (`/Library/Preferences/...`) z `become: true`, użytkownika bez
- [ ] Handlery restartujące Dock, Finder, SystemUIServer
- [ ] Bez profili konfiguracyjnych i MDM: tylko to, co da się zmienić przez `defaults`, `pmset`, `systemsetup`, `scutil`

Granice: zasilanie i logowanie na Macu z VM ustawia rola `vmhost` (to wymagania tego obszaru). Gdy ten sam klucz zechce ustawiać inna rola, właścicielem zostaje jedna z nich (docs/conventions.md).
