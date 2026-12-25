// Samples for menu-guard.mjs. `ask`: a person says the message asks the user to
// choose from numbered options in text. `miss` and `falseHit` mark the samples
// the guard is known to get wrong; the spec states their number.
// Group `recorded`: all 22 turn-final messages of 2026-12-23 and 2026-12-24 that
// hold a numbered list and one of 2026-12-25 (r22), rewritten sentence by sentence: same structure, lead
// line, list and closing, other subject, no names, paths or quotes. Groups `cs`
// and `en` are hand-made.
export const samples = [
  // --- recorded, asks (10) ---
  { id: 'r01', group: 'recorded', ask: true, text: `**Zpráva o skladu** je hotová. Výsledek se proti zkušebnímu běhu nezměnil:
- 10 nálezů: 6 duplicit, 2 zastaralé odkazy, 2 prázdné záznamy.
- Nic se nedá bezpečně smazat.

Návrh první dávky:
1. **Sloučit 6 duplicit a opravit 2 odkazy (doporučuju):** malá práce, pak kontrola.
2. **K tomu prověřit 2 prázdné záznamy:** jeden se přeskočil ve 40 ze 40 běhů.
3. **Zatím nic, nejdřív vydání.**` },
  { id: 'r02', group: 'recorded', ask: true, text: `**Co s tím:** navrhuju malou navazující práci, která:
- naučí kontrolu hledat prázdné záznamy;
- odstraní těch 7, co tu jsou.

Do běžící práce to nepřidávám. Kdy ji pustit?
1. **Před vydáním (doporučuju):** nástroj vyjde rovnou bez téhle chyby.
2. **Až po vydání:** vyjde dřív, ale s falešnou nulou.` },
  { id: 'r03', group: 'recorded', ask: true, text: `**Všechno teď stojí a čeká na tvoje rozhodnutí.** Nic neběží.

**Co neprošlo:** druhá kontrola znovu vrátila nové pravidlo. Limit kol je vyčerpaný.

**Jak dál?**
1. **Ještě jedno kolo (doporučuju).** Povolíš kolo navíc a zúžení slibu. Oprava ještě neprošla kontrolou.
2. **Rozdělit.** Teď se dodá jen první polovina, druhá dostane vlastní zadání.
3. **Odložit.** Dávka zůstane rozpracovaná.

Ostatní práce čekají na tuhle dávku. Stačí odpovědět číslem.` },
  { id: 'r04', group: 'recorded', ask: true, text: `**Moje předchozí doporučení nevyšlo.** Každé kolo najde další variantu zápisu.

**Jak dál?**
1. **Rozdělit (doporučuju).** Teď se dodá odebrání starých záznamů, pravidlo půjde do vlastního zadání.
2. **Ještě jedno kolo.** Opraví se poslední nálezy, ale zase to nemusí projít.
3. **Odložit celou dávku.**

U jedničky by vydání čekalo jen na odebrání záznamů, ne na nové pravidlo. Samotná kontrola nic nemaže, archivuje se až po tvém schválení.

Stačí odpovědět číslem.` },
  { id: 'r05', group: 'recorded', ask: true, text: `**Co dávka přináší:** 0 duplicit (dřív 6) a 0 zastaralých odkazů (dřív 2). Má to dvě nevýhody:
- **Víc duplicit přehlédne.**
- **Je pomalejší:** asi 4,5 s místo 1,5 s.

**Jak dál?**
1. **Podepsat a vydat (doporučuju).** Hned potom spustím další práci.
2. **Nejdřív opravit výběr.** Rozšíří to zadání.
3. **Nevydávat**, návrh zůstane otevřený.` },
  { id: 'r06', group: 'recorded', ask: true, text: `**Co navrhuju dělat autonomně:**
1. **Ochrana před ztrátou práce.** Tohle bych spustil hned:
   - souhlas daný jedné práci může platit i pro další,
   - úklid může smazat složku se skrytou úpravou.
2. **Testy, které padají při zátěži.**
3. **Úklid odložených úkolů.** Body 2 a 3 bych zařadil až potom.

**Co nechám na tobě:**
- **Studii** o novém oboru, je 76 dní jen návrh.

**Jak dál?**
1. **Vydat návrh a spustit bod 1, pak body 2 a 3 (doporučuju).** Každá oprava půjde zvlášť.
2. **Jen vydat návrh** a držet se dosavadního pořadí.
3. **Nic nepřidávat.**` },
  { id: 'r07', group: 'recorded', ask: true, text: `Než ty další opravy spustím, potvrď mi prosím rozsah:

| | Udělám | Neudělám | Co se změní |
|---|---|---|---|
| **Část A** | Povolím zápis | Úplné vypnutí ochrany | Přístup na internet |
| **Část B** | Měření | Blokování | Přibude záznam časů |

Část D mění pravidla kontrol, takže k ní připravím varianty zvlášť.

1. **Potvrdit vše v tabulce (doporučuju).**
2. **Potvrdit bez sítě.** Je to bezpečnější, ale je to větší zásah.
3. **Upravit rozsah.**` },
  { id: 'r08', group: 'recorded', ask: true, text: `**Co z toho zatím není:** žádné zjištění ani doporučení. Počítá se s jedním dnem práce.

**Chceš tu studii spustit?**
1. **Ano, až po kontrole (doporučuju).** Teď už běží tři práce.
2. **Ano, hned**, souběžně s ostatními.
3. **Zatím ne**, zadání zůstane jako koncept.` },
  { id: 'r09', group: 'recorded', ask: true, text: `| Krok | Odhad |
|---|---|
| Oprava a kontrola | asi 2 hodiny |
| Vydání | asi 30 minut |

**Jde to i dřív.** Kontrola na vydání technicky nezávisí, čeká jen kvůli domluvenému pořadí.

1. **Spustit hned po první dávce, souběžně (doporučuju).** Zpráva by mohla být už dnes odpoledne.
2. **Spustit hned teď.** Poběží čtyři práce najednou.
3. **Nechat pořadí, jak je.**` },
  { id: 'r10', group: 'recorded', ask: true, text: `**Čekat ale nemusí.** Je to čtení a psaní. To jsem při své první radě nezohlednil.

1. **Spustit studii hned (doporučuju).** Výsledek přijde jako dokument.
2. **Nechat až po kontrole**, jak jsme se domluvili.
3. **Odložit na neurčito.** Zadání zůstane jako koncept.` },
  // --- recorded, no request to choose (13) ---
  { id: 'r11', group: 'recorded', ask: false, text: `Zadání je odeslané a po zelených kontrolách se vydá samo.

**Pořadí:**
1. Doběhne první dávka, zkontroluju ji a vydám.
2. Spustím práci na prázdné záznamy.
3. Vydám novou verzi.

Rozhodovat teď nic nemusíš.` },
  { id: 'r12', group: 'recorded', ask: false, text: `Dobře, kontrolu spustím až potom.

**Pořadí:**
1. **První dávka** (duplicity, odkazy): běží.
2. **Prázdné záznamy:** pustím hned po ní.
3. **Vydání**, jak jsme se domluvili.
4. **Kontrola:** opravy schválíš po dávkách.

Teď od tebe nic nepotřebuju.` },
  { id: 'r13', group: 'recorded', ask: false, text: `Platí: **kontrolu spustím hned po první dávce.**

Nové pořadí:
1. **První dávka** dostane opravu. Pak se tě zeptám na podpis.
2. **Prázdné záznamy a kontrola** poběží zároveň.
3. **Vydání** na kontrolu nečeká.
4. **První zprávu** ti pošlu, jakmile bude hotová. O opravách rozhodneš ty.

Další krok od tebe bude až podpis.` },
  { id: 'r14', group: 'recorded', ask: false, text: `**Tři práce jsou v kontrole a nic zatím nečeká na tebe.**

| Práce | Stav |
|---|---|
| **První** | Výběr je opravený. |
| **Druhá** | Skutečná chyba, bude potřebovat další běh. |

**Co bude dál:**
1. Po kontrole ti pošlu výsledek k podpisu.
2. Hned potom spustím prázdné záznamy.
3. Měření čeká na volnou kapacitu.

K podpisu to bude spíš za 1–2 hodiny.` },
  { id: 'r15', group: 'recorded', ask: false, text: `**Zadání pokusu je napsané.**

**Otázka, na které se to vyzkouší:** má se nástroj nabízet jako placená služba, nebo zůstat otevřený?

**Jak to proběhne:**
1. Připravím podklady, pro i proti každé možnosti.
2. Proběhnou čtyři běhy.
3. Výsledky posoudí nezávislý hodnotitel.
4. Vyhodnotí se to podle hranic, které jsi potvrdil.

**Co dostaneš:** odpověď, jestli má rozšíření smysl.` },
  { id: 'r16', group: 'recorded', ask: false, text: `**Zbývající práce ještě plně neprošly:**

| Práce | Stav |
|---|---|
| **A** | Skoro hotovo |

**Další v pořadí:**
1. **Část A** pustím, jakmile některá skončí.
2. **Vydání** po prázdných záznamech.
3. **Zprávu** dostaneš, až projde kontrolou.

Od tebe teď nic nepotřebuju.` },
  { id: 'r17', group: 'recorded', ask: false, text: `**Čtyři práce běží a nic nečeká na tebe.**

**Co bude dál:**
1. Vydání prázdných záznamů a pak opravy mazání.
2. **Nová verze** hned po nich. Pokud kontrola projde napoprvé, čekám ji dnes večer.
3. Pokus, bezpečné zápisy a měření, postupně podle volné kapacity.` },
  { id: 'r18', group: 'recorded', ask: false, text: `**Do vydání chybí už jen jedna práce:**
1. Dostala pokyn převzít nový stav. Odhaduju to asi na hodinu.
2. Pak změnu projdu a vydám. Kdyby v ní bylo něco navíc, zeptám se tě v menu.
3. Hned potom připravím novou verzi.

**Vedle toho běží:**
- **Kontrola:** nezávislá validace.

Od tebe teď nic nepotřebuju.` },
  { id: 'r19', group: 'recorded', ask: false, text: `**Ve vydání je šest změn:**
1. nový nástroj na kontrolu záznamů
2. kontrola už nehlásí rozdílné záznamy jako duplicity
3. souhlas platí jen pro svou práci
4. úklid už potichu nezahodí tvoje úpravy

**Po vydání** spustím opravu nestabilních testů.` },
  { id: 'r20', group: 'recorded', ask: false, text: `**Teď běží tři práce:**
1. kontrola, další kolo
2. nestabilní testy
3. bezpečné zápisy

Až některá skončí, spustím měření. Od tebe teď nic nepotřebuju.` },
  { id: 'r21', group: 'recorded', ask: false, text: `**Čeká, až se uvolní místo:**
1. měření kroků
2. pravidlo o otázkách a jeho hlídání
3. pokus, až bude počítač méně vytížený

**Co po tobě budu chtít:**
- **Kontrola:** když projde, podpis. Když neprojde, rozhodnutí, jak dál.
- **Příští vydání:** tvoje slovo.` },
  { id: 'r22', group: 'recorded', ask: false, text: `**Oprava je zatím vrácená k úpravě.** V kódu jsem našel dva problémy:

1. **Oslabila by ochranu.** Příkaz se schoval do pomocného skriptu.
2. **Měření by lhalo.** Testy zapisují do ostrého záznamu.

Po opravě proběhne nová kontrola. Pak se tě zeptám na podpis.` },
  { id: 'r23', group: 'recorded', ask: false, text: `**Dvě práce potřebné pro vydání čekají na kontroly.**

**Co bude dál:**
1. Vydám obě, jakmile budou zelené.
2. **Novou verzi** hned potom. Čekám ji dnes večer.
3. Zbytek půjde podle dosavadního plánu, pokud nestihne vydání sám.` },
  // --- hand-made, Czech ---
  { id: 'c01', group: 'cs', ask: true, text: 'Mám dvě cesty.\n\nKterou možnost chceš?\n1) Opravit teď\n2) Odložit' },
  { id: 'c02', group: 'cs', ask: true, text: 'Vyber jednu možnost:\n\n1. Smazat staré záznamy\n2. Nechat je být' },
  { id: 'c03', group: 'cs', ask: true, text: 'Databázi lze převést dvěma způsoby:\n\n1. Naráz, s výpadkem pět minut.\n2. Po částech, bez výpadku.\n\nKterý preferuješ?' },
  { id: 'c04', group: 'cs', ask: true, text: 'Lze to udělat takhle:\n1. Rychle\n2. Důkladně\n\nNapiš číslo varianty.' },
  { id: 'c05', group: 'cs', ask: true, text: 'Mám to nasadit?\n\n1. Ano, hned\n2. Ne, počkat do pondělí' },
  { id: 'c06', group: 'cs', ask: true, miss: true, text: 'Návrh čeká na tvé slovo:\n1. Vydat\n2. Zatím nevydávat' },
  { id: 'c07', group: 'cs', ask: true, miss: true, text: 'Chceš-li to urychlit:\n1. Vzít drobnosti najednou.\n2. Pustit dvě práce souběžně.\n3. Nechat to být.' },
  { id: 'c08', group: 'cs', ask: false, text: 'Postup instalace:\n1. Stáhni balík.\n2. Spusť instalátor.\n3. Restartuj počítač.\n\nMám pokračovat?' },
  { id: 'c09', group: 'cs', ask: false, text: 'V dokumentaci je tenhle příklad:\n\n> Jak dál?\n> 1. Ano (doporučuju)\n> 2. Ne\n\nTakhle otázku psát nemáš.' },
  { id: 'c10', group: 'cs', ask: false, text: 'Skript vypíše:\n\n```text\nJak dál?\n1. Ano (doporučuju)\n2. Ne\nStačí odpovědět číslem.\n```\n\nChování se nezměnilo.' },
  { id: 'c11', group: 'cs', ask: false, text: 'Agent napsal „Jak dál? Stačí odpovědět číslem“. Proč to vadí:\n1. Menu se neukáže.\n2. Odpověď se musí psát.' },
  { id: 'c12', group: 'cs', ask: false, text: 'Prošlo obojí:\n1. sestavení\n2. testy\n\nMám to teď odeslat?' },
  { id: 'c13', group: 'cs', ask: false, text: 'Rozhodli jsme takhle:\n\nJak dál?\n1. Vydat (doporučuju)\n2. Počkat\n\n' + 'Vybrána byla první cesta a práce na ní už skončila. '.repeat(20) },
  { id: 'c14', group: 'cs', ask: false, falseHit: true, text: 'Před aktualizací udělej tohle:\n1. Zálohuj databázi (doporučeno).\n2. Zastav službu.\n3. Spusť převod.' },
  { id: 'c15', group: 'cs', ask: false, text: 'Potřebuju od tebe tři údaje:\n1. adresu serveru\n2. číslo portu\n3. jméno účtu' },
  // --- hand-made, English ---
  { id: 'e01', group: 'en', ask: true, text: 'The build works again.\n\nHow should I proceed?\n1. Release now\n2. Wait for the review' },
  { id: 'e02', group: 'en', ask: true, text: 'Two intakes are waiting:\n\n1. **Ship the first one (recommended).** Small and tested.\n2. Ship the second one.\n3. Neither for now.' },
  { id: 'e03', group: 'en', ask: true, text: 'There are two ways to fix this:\n\n1. Patch the parser.\n2. Replace the parser.\n\nWhich one do you prefer?' },
  { id: 'e04', group: 'en', ask: true, text: 'Pick one:\n1) Keep the old format\n2) Convert everything' },
  { id: 'e05', group: 'en', ask: true, text: 'Do you want me to open the pull request?\n\n(1) Yes\n(2) No, show me the diff first\n\nReply with a number.' },
  { id: 'e06', group: 'en', ask: true, text: 'Options for the cache:\n1. Memory\n2. Disk\n\nLet me know which you want and I will start.' },
  { id: 'e07', group: 'en', ask: true, miss: true, text: 'The migration can go either way, your call:\n1. In one step\n2. Table by table' },
  { id: 'e08', group: 'en', ask: true, miss: true, text: 'Next on the list:\n1. Fix the flaky test\n2. Cut the release\n3. Nothing for now\n\nWhat sounds best?' },
  { id: 'e09', group: 'en', ask: false, text: 'Done. What changed?\n1. The parser accepts tabs.\n2. The error names the line.' },
  { id: 'e10', group: 'en', ask: false, text: 'To reproduce:\n1. Start the server.\n2. Open the page.\n3. Pick one of the rows.\n\nThe page stays empty.' },
  { id: 'e11', group: 'en', ask: false, text: 'The prompt prints this:\n\n~~~\nWhich option do you want?\n1. Yes (recommended)\n2. No\n~~~' },
  { id: 'e12', group: 'en', ask: false, text: 'Findings, most severe first:\n1. The lock is never released.\n2. The log grows without a limit.\n\nShould I fix them now?' },
  { id: 'e13', group: 'en', ask: false, text: '| Step | Result |\n|---|---|\n| 1. build | ok |\n| 2. tests | ok |\n\nAll 156 suites passed.' },
  { id: 'e14', group: 'en', ask: false, text: 'Deploy steps:\n1. Build the image (not recommended on a laptop).\n2. Push it.' },
  { id: 'e15', group: 'en', ask: false, falseHit: true, text: 'Do you want to know how it works? In short:\n\nWould you like the details?\n1. The client sends a request.\n2. The server checks the token.' },
  { id: 'e16', group: 'en', ask: false, text: 'Shipped 1. and 2. of the plan. Which of them matters more is up to the metrics.' },
];
