# Rola dotfiles (szkielet)

Status: brak logiki, tylko kontrakt.

## Plan
- [ ] Repozytorium dotfiles (`dotfiles_repo`) klonowane do katalogu domowego `dotfiles_user` (`ansible.builtin.git`)
- [ ] Linki symboliczne do plików (`ansible.builtin.file`, `state: link`), bez nadpisywania istniejących plików bez kopii
- [ ] PATH dla narzędzi uv (`~/.local/bin`) i Homebrew w `~/.zprofile` zamiast modyfikacji przez instalatory
- [ ] Pakiety potrzebne do dotfiles zgłaszane przez `homebrew` / `tasks_from: packages`

Zadania działają bez `become`: pliki należą do użytkownika.
