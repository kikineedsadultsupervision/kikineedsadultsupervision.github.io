# kiki.exe

retro desktop portfolio. stars, glass windows, a cookie game.
there may or may not be something else in here.

## setup (for me, future me, whoever)

### 1. site
1. new github account. make a public repo called `<username>.github.io`
2. upload `index.html`, `corner.sql`, `README.md` and the `.github` folder
3. settings > pages > deploy from branch > `main` / root
4. site lives at `https://<username>.github.io`

### 2. database (supabase, free)
1. make a supabase account with an email, new project
2. sql editor > paste all of `corner.sql` > run
3. authentication > sign in / providers > email: turn **confirm email off**. leave sign ups on
4. project settings > api keys: copy the project url and the **publishable / anon** key
5. paste both into `corner_cfg` near the top of the script in `index.html`

never put the `service_role` / secret key anywhere in this repo. it skips every rule.

### 3. keep it awake
free projects pause after a week of no activity.
repo settings > secrets and variables > actions: add `supabase_url` and `supabase_key` (the anon one).
the workflow in `.github/workflows/keep_alive.yml` pokes it every 3 days.

## the vault
- panes stack side by side like obsidian stacked tabs. the column button top right switches to normal tabs
- the pop out button on any note (or double click its spine) turns it into a floating window. drag the bar, resize from the corner, double click the bar to go big, dock button to put it back
- the + button makes a sticky note visitors can write on and export as `note_for_kiki.md`.
  put an email in `contact_email` (top of the script) and stickies also get an email button
- the gear button cycles lavender / rose / grey

## how the naughty corner works
- accounts: username + password. usernames are turned into fake emails (`name@fake_domain`), no mail is sent.
  if supabase says the email is invalid, change `fake_domain` in `corner_cfg`
- rooms are cookie flavours. typing a flavour that exists puts you in that jar
- new flavours need 3+ words so they can't be guessed
- 5 wrong flavours in 10 minutes = locked out for a bit. 5 new rooms a day max
- non-members can't see a room, its name, its members or its messages. that's enforced by the database rules, not the website
- lost your password = lost your account (no email to reset). delete the user in supabase and make a new one
