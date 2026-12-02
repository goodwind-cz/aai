# Jedna volba v chatu nebo v panelu

Agent nabídne dvě možnosti pro ukázkovou změnu. Můžete odpovědět v původním chatu nebo kliknout na tlačítko v lokálním panelu. Obě odpovědi míří na stejnou otázku. Po první přijaté odpovědi má agent sám zapsat výsledek a oznámit ho v původní konverzaci.

## Vyzkoušení

### Běžný příjem ve vlastním projektu

V checkoutu AAI s touto změnou spusťte `node .aai/scripts/aai-sync.mjs /cesta/k/projektu --profile core`. Použijte Node.js 24 nebo Node.js 22 s vestavěným `node:sqlite`. Pro první vyzkoušení použijte samostatnou pracovní větev projektu.

- **Codex Desktop:** otevřete cílový projekt a v novém chatu napište „Použij AAI intake. Přidej kontaktní formulář, který při opakovaném odeslání se stejným klíčem a obsahem vytvoří jeden záznam.“
- **Claude Code:** spusťte `claude` v kořeni cílového projektu a zadejte stejný požadavek.

Pokud projekt už stanoví chování při opakování, AAI je převezme se zdrojem. Jinak nabídne návrat k původnímu výsledku nebo oznámení, že požadavek už byl zpracován. Odpovězte jednou v původním chatu nebo přes lokální odkaz, který agent vypíše. Výběr se uloží do specifikace a úloha přejde do Plánování. Panel vyžaduje místní připojení k `127.0.0.1`; v prostředí bez něj funguje odpověď v chatu. Claude Code v režimu ručního schvalování může ještě vyžádat oprávnění k nástroji.

Pro CSV zkuste „Přidej import objednávek z CSV se sloupci SKU a množství. U chybných řádků potřebuji číslo řádku.“ Pokud pravidlo chybí, volby určí, zda zamítnout celou dávku nebo zapsat platné řádky.

### Původní samostatná ukázka

**Codex Desktop.** V tomto projektu napište „Vyzkoušej prototyp rozhodovacího panelu podle prototypes/decision-panel/AGENTS.md“. Agent otevře otázku a pošle odkaz na panel. V chatu můžete odpovědět číslem nebo názvem volby. Pro otevření panelu potřebuje prostředí povolit naslouchání na lokální adrese. [Postup pro agenta](./AGENTS.md)

**Claude Code na macOS.** Z terminálu v projektu otevřete ukázkovou relaci níže uvedeným příkazem. Spouštěč vypíše odkaz a připojí terminál, ve kterém můžete normálně odpovídat. Potřebujete přihlášený Claude Code a Python 3 se standardním modulem `pty`. Při prvním otevření pracovního adresáře může Claude požádat o důvěru. [Adaptér pro Claude](./claude-adapter.mjs)

```sh
node prototypes/decision-panel/claude.mjs
```

Oba klienti používají Node s vestavěným `node:sqlite`. Prototyp byl spuštěn s Node 22.23.1. Načítá se jen při vyžádání této ukázky.

## Jak úloha pokračuje

- HTML obsluhuje lokální proces AAI na `127.0.0.1`. Každá otázka má vlastní odkaz s náhodným klíčem. Panel přijme jen jednu ze dvou deklarovaných hodnot.
- Codex udržuje nástroj otevřený v původním tahu. Volba z panelu nástroj probudí. Volbu z chatu zapíše agent ve stejném pracovním adresáři se stejným `CODEX_THREAD_ID`.
- Claude používá vyhrazený interaktivní terminál. Po výběru v panelu předá adaptér odpověď do stejné relace. Restart po pádu adaptéru používá původní ID relace a uložený výsledek. Po běžném ukončení lze stejnou ukázku znovu otevřít pomocí `--resume UUID`.
- SQLite uchovává odděleně přijetí volby a provedení ukázkové akce. Každá otázka může mít pouze jeden řádek výsledku. Pozdní odpověď z druhého místa vrátí vítěznou volbu. Pro nasazení s dalšími účinky by například vytvoření objednávky potřebovalo vlastní klíč pro bezpečné opakování požadavku.

Výchozí data jsou v ignorovaném adresáři `.runtime/` u prototypu. Codex vyžaduje aktivní chat. Spouštěč Claude obnovuje pád jím spravovaného adaptéru během svého běhu. Po úplném vypnutí počítače se obě aplikace obnovují běžným způsobem.

## Kontrola obnovy ve vlastním projektu

Po aktualizaci AAI spusťte z kořene projektu s Node.js 24 na macOS, Linuxu nebo
ve WSL:

```sh
node .aai/scripts/intake-crash-check.mjs
```

Dva řádky `event: "pass"` potvrzují skutečný pád po přijetí volby a po zápisu
specifikace, obnovu stejné úlohy, jediný zápis a předání do Planning. Příkaz
použije dočasný cvičný formulář a používá lokální panel, pokud je dostupný.

Pro zkoušku s jednou skutečnou odpovědí zadejte v **Codex Desktop** nebo v
interaktivním **Claude Code** tuto instrukci:

> Spusť `node .aai/scripts/intake-crash-check.mjs --interactive`. V Codexu nech
> příkaz běžet s průběžným výstupem, v Claude Code na pozadí. Při `event: waiting`
> zobraz `choices` jako číslované možnosti v běžném textu a připoj odkaz `panel`,
> pokud je dostupný. Při mé odpovědi v chatu spusť `chat.executable` s `chat.args`
> v adresáři `chat.cwd` a na konec přidej ID vybrané volby. Po kliknutí v panelu
> počkej na původní příkaz. Ohlas oba výsledky.

Volbu zadáte jednou. Druhý pokus použije uloženou odpověď automaticky. V Claude
Code může běžné nastavení oprávnění vyžádat schválení nástroje.

## Opakovatelná kontrola

```sh
bash .aai/scripts/aai-run-tests.sh node --test prototypes/decision-panel/*.test.mjs
```

Testy s HTTP potřebují lokální socket. Test pádu ukončí po potvrzeném zápisu vyhrazený proces signálem SIGKILL. Po obnově ověří uloženou odpověď a počet skutečných aplikací.

## Co se ověřilo přímo v aplikacích

| Prostředí | Vstup | Pozorovaný výsledek |
|---|---|---|
| Codex Desktop, původní chat | Tlačítko v integrovaném prohlížeči | Chat převzal volbu `partial` a jednou provedl navazující akci. |
| Codex Desktop, tentýž chat | Odpověď „Vše atomicky“ v nativní nabídce | Čekající nástroj se ukončil, agent jednou provedl akci a ve stejném chatu oznámil výsledek. |
| Claude Code 2.1.332 na macOS | Odpověď `2` do interaktivního terminálu | Claude zaznamenal `partial`, provedl akci a ve stejné relaci oznámil výsledek. |
| Claude Code 2.1.332 na macOS | Tlačítko v prohlížeči | Claude zaznamenal `atomic`. Háček Stop před volbou i po provedení hlásil stejné ID relace. |
| Codex Desktop, záměrný pád | SIGKILL po potvrzení volby v panelu | Adaptér skončil s kódem 137 při nule aplikací. Stejný chat po obnově provedl akci jednou. Druhý pokus vrátil `applied: false`, počet zůstal 1. |
| Claude Code, obnovená relace | Již uložená odpověď před aplikací | Claude po obnovení načetl vítěznou volbu a provedl akci jednou bez nové otázky. |
