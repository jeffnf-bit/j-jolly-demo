# J-Jolly — sviluppo e collaudo
Il ramo dev/lancio-j-jolly parte dalla Home approvata. Il punto d’ingresso in sviluppo è iphone-finale.html. index.html e iphone-demo.html sono ingressi precedenti. Il server locale espone soltanto la pagina in sviluppo su 127.0.0.1.

## Avvio
Dalla radice eseguire `python dev/serve.py` e aprire http://127.0.0.1:8765. Le categorie e i percorsi dimostrativi sono disponibili offline salvo le fotografie esterne. Il server usa per impostazione predefinita il progetto Supabase j-jolly-staging in eu-west-1. Impostando JJ_LOCAL_PUBLISHABLE_KEY si seleziona invece il backend locale su 127.0.0.1:54321. Le chiavi di servizio devono restare sul backend.

## Verifiche ripetibili
Eseguire `node --test tests/navigation.cjs`. Per il browser installare Playwright per Python e Chromium, poi eseguire `python -m unittest discover -s tests`. Per un Chromium già installato impostare CHROMIUM al percorso del binario. Il test esegue tre larghezze, apre tutte le categorie, controlla il modulo candidato e verifica il routing del profilo con identità sintetica. Intercetta le richieste esterne. OAuth, sessioni reali, consegna email, acquisti e correttezza delle autorizzazioni richiedono test distinti.

## Inventario del 5 dicembre 2026
Il progetto Supabase eonzfwojeuisfafyiean risponde ACTIVE_HEALTHY. Nel public risultano 14 tabelle con RLS attiva, 23 policy, 6 servizi e 2 piani. Le restanti 12 tabelle riportano zero righe. Storage riporta zero bucket. Il catalogo delle funzioni comprende request_booking, respond_to_booking, cancel_booking, confirm_arrival e complete_booking. La loro presenza documenta l’implementazione sul server, mentre il collaudo dei diversi ruoli è aperto.

Il ramo corregge un ReferenceError nel routing post-login e limita il collegamento al database del nuovo ingresso di sviluppo al loopback. Il prototipo contiene ancora persone, disponibilità e prezzi dimostrativi. L’assistente presente usa regole locali. Il ripristino di un backup, le verifiche di concorrenza, gli accessi documentali e le integrazioni esterne restano aperti. Il gestore deve mantenere chiuse le candidature documentali e i pagamenti fino ai collaudi e alle approvazioni previste nella issue 1.

## Collaudo del backend separato
Le due migrazioni in supabase/migrations riproducono lo schema applicativo e il catalogo iniziale su un progetto Supabase vuoto. Il test tests/prenotazione_staging.sql crea identità sintetiche e conclude con rollback. Verifica richiesta, sovrapposizione sequenziale, riservatezza indirizzo, accettazione, chat, PIN, completamento e recensione. Il ripristino integrale di Auth e della configurazione del progetto rimane da verificare.
