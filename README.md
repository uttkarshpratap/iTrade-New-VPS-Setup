# iTrade - new VPS setup

Sets up a new Windows VPS for iTrade. You answer a few questions; the rest runs by itself.
The program itself comes from the main repo, iTrade-VPS-Setup.

## Run it

1. On the **new VPS**, open this page in the browser, sign in to GitHub, then **Code > Download ZIP**.
2. Right-click the ZIP > **Extract All**.
3. Double-click **START.bat** and allow administrator rights.
   (If Windows shows a blue warning: **More info > Run anyway**.)
4. Answer the questions, then type `y`. If a GitHub window opens, sign in.

## What it asks

| Question | Note |
| --- | --- |
| VPS ID | A **new** number, for example `0002`. Never the number of another VPS: it would write over that VPS in the Google Sheet. |
| VPS IP | Shown in Telegram and the Sheet. |
| Number of MT5 terminals | They become `MT5-0001`, `MT5-0002` ... |
| Dashboard password | 8 characters or more. Only a salted hash is saved. |
| Telegram token + chat ID | Enter = skip. Use a **separate bot for each VPS**; the chat can be the same. |
| Google Sheet URL + key | Enter = skip. **Same** as on your other VPS. |

## What it does

- Installs Python, Git and MetaTrader 5 if they are missing (from their own sites, signature checked).
- Downloads iTrade to `C:\iTrade\app` and saves the settings in `C:\iTrade\local` (only on this VPS, never in GitHub).
- Makes the terminals in `C:\MT5\terminals`, builds the EA and puts it in each new one.
- Starts the dashboard, and again each time you sign in to Windows. Address: `http://127.0.0.1:<8000 + VPS ID>`.

If your broker needs its own MT5, install that one and copy its folder to `C:\MT5\template` before you start.

## Still by hand

For each MT5: Start it in the dashboard, log in, allow algorithmic trading, drag iTrade onto **one** chart.
Then set the roles and make the copy groups. A demo and its real account must be on the **same** VPS.

## Later

- **More terminals:** run START.bat again and type the new total. Existing terminals and settings are not changed.
- **If it stopped with an error:** fix what the message says and run START.bat again.
- **Update iTrade:** `cd C:\iTrade\app; git pull`, then use the dashboard as usual.
- **Do not copy `C:\iTrade\local` from another VPS:** it holds that VPS's ID, and its saved MT5 passwords do not open here.
