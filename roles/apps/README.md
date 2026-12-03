# Rola apps (szkielet)

Status: brak logiki, tylko kontrakt.

## Plan
- [ ] Listy `apps_formulae` i `apps_casks` w inventory, instalowane wyłącznie przez rolę `homebrew` (`include_role` z `tasks_from: packages`), żeby był jeden właściciel Homebrew
- [ ] Aplikacje z App Store przez `mas` (wymaga zalogowania do App Store w sesji graficznej, więc raczej krok ręczny)
- [ ] Wyjątki zapory dla aplikacji nasłuchujących w sieci jako `firewall_exceptions_apps` w inventory (docs/conventions.md)
