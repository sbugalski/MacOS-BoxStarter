# Rola firewall (szkielet)

Status: brak logiki, tylko kontrakt. Jedyna rola, która zmienia zaporę aplikacji macOS (`/usr/libexec/ApplicationFirewall/socketfilterfw`). Inne role tylko odczytują jej stan do raportów.

## Kontrakt wyjątków
Każdy obszar definiuje w inventory zmienną `firewall_exceptions_<obszar>` (lista), np. `firewall_exceptions_vmhost` w `inventory/group_vars/vm_hosts/main.yml`:

```yaml
firewall_exceptions_vmhost:
  - name: Lima (przekierowanie portów VM)
    program: /opt/homebrew/bin/limactl   # ścieżka lub link; rola rozwiązuje realpath
    action: allow                        # allow | block
```

Rola scala wszystkie zmienne pasujące do `^firewall_exceptions_.+` (`query('ansible.builtin.varnames', ...)`). Szczegóły i uzasadnienie: docs/conventions.md.

## Plan
- [ ] Stan globalny: `--setglobalstate`, `--setstealthmode`, `--setblockall` z `firewall_*`
- [ ] Wyjątki: rozwiązanie realpath (`ansible.builtin.stat` z `follow: true`), `--add` + `--unblockapp`/`--blockapp`, idempotentnie na podstawie `--listapps`
- [ ] Wpisy dla nieistniejących już ścieżek (np. stary Cellar po `brew upgrade` limy) raportowane i usuwane (`--remove`)
- [ ] Ponowne uruchomienie obszaru po `brew upgrade`, bo realpath binariów Homebrew się zmienia
