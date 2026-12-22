# Example bots

Each folder is a complete bot. Run one from the folder that contains veyfert, with the bot's
token and a test server, where its commands appear at once:

```sh
DISCORD_TOKEN=... GUILD_ID=... v -path "@vlib|@vmodules|$PWD" run veyfert/examples/moderation
```

Without `GUILD_ID`, the commands are uploaded globally. Privileged intents must also be enabled
in the Developer Portal, under Bot; the table says which bots need them. CI builds every bot with
warnings as errors.

| Bot | What it does | What it shows | Privileged intents |
|---|---|---|---|
| [basic](basic/main.v) | Ping, a search with autocomplete, settings, a slow command, context menus | Options, subcommands, guards, prefix commands, deferring | — |
| [components](components/main.v) | Buttons, a select menu, a confirmation, a modal, a poll, a card | Components v1 and v2, modals, waiting for a click | — |
| [moderation](moderation/main.v) | Ban, unban, kick, timeout, purge and warnings | Permissions, the role hierarchy, DMs, `check_options`, one error hook for every command, prefix commands | — |
| [welcome](welcome/main.v) | Greets new members with a card and a role, and says goodbye | Gateway events as plain functions, the cache, allowed mentions, settings from the environment | Server Members |
| [tickets](tickets/main.v) | A panel button opens a form, the form opens a private thread with the staff, closing it logs a transcript | Buttons, a modal with dependencies, a handler guard, data in the custom ID, threads, files | — |
| [role-menu](role-menu/main.v) | An admin picks roles; members take them or give them back from a menu | A role select, `wait_for_component`, resolved data, a string select, deferred answers | — |
| [levels](levels/main.v) | XP for talking, level-up announcements, `/rank` and `/leaderboard`, saved to a JSON file | Message events, a custom event with `emit`, shared state, the Scheduler plugin, the `client_close` hook | — |
| [tictactoe](tictactoe/main.v) | Tic-tac-toe with buttons, against a member or against the bot | State in custom IDs (no storage), a prefix route, updating the message, disabled buttons | — |
| [reminders](reminders/main.v) | `/remind when:1h30m what:...`, then lists and cancels them; delivered by DM when the channel is closed | Autocomplete, `check_options`, subcommands, the Scheduler plugin, a JSON file written safely | — |
| [tags](tags/main.v) | Saved answers per server: create and edit them in a form, post them with `/tag show` or `@bot t name` | A modal for creating and editing (`CustomIdRegex`), shared autocomplete, a prefix-only command, no pings | — |
| [starboard](starboard/main.v) | Reposts messages that get enough ⭐ and keeps the count up to date | Reaction events, the REST shorters, Discord as storage (finding its posts after a restart) | — |
| [giveaway](giveaway/main.v) | Giveaways with an Enter button; draws the winners when they end, and ends or rerolls them from the message | Message context menus, an update plus an ephemeral followup, the Scheduler plugin, a JSON file | — |
| [logs](logs/main.v) | Logs edited and deleted messages with what they said, joins, leaves, role and nickname changes, and who banned or kicked whom | Update and delete events with their `old` value, the message cache, the audit log event, files | Server Members, Message Content |
| [economy](economy/main.v) | Daily and hourly coins, payments between members, a balance and a leaderboard, kept in a JSON file | A cooldown store of your own (`cooldown_in`), guards as fields, dependencies in commands, an `on_guard_stop` hook for every command, `allowed_mentions` | — |
| [trivia](trivia/main.v) | Questions with four buttons that everyone in the channel can answer, who was right, and the final scores | `collect_components` with `anyone`, followups and editing them, `fetch_response`, `interaction_workers`, relative timestamps | — |
| [counting](counting/main.v) | A counting channel: one number each, never twice in a row; a wrong number starts over, and a new record gets a trophy | Message listeners in order with `workers: 1`, reactions, replies, message deletions, state in a JSON file | Message Content |
| [suggestions](suggestions/main.v) | `/suggest` opens a form; the suggestion gets vote buttons and a thread, and the staff approve or deny it with a reason | Modals opened from buttons, `texts` above an input, a guard of your own, custom IDs that carry data, threads from a message, a deferred answer | — |
| [info](info/main.v) | What there is to know about a user, the server, a role, a channel or a message | Subcommands, user and message context menus, cache and REST reads, `force`, member counts by role, CDN images, link buttons | — |
| [afk](afk/main.v) | `/afk` says that you are away; whoever mentions you is told why, and your next message ends it | Mentions without the Message Content intent, `allowed_mentions`, state in memory shared by commands and listeners | — |
| [embed-builder](embed-builder/main.v) | A form builds an embed, previewed only to you, that you edit and send to a channel | Modals with a color picker and prefilled fields, channel selects, a draft kept in the message itself, permissions of the user in a channel | — |
| [automod](automod/main.v) | Deletes banned words, invites, mass mentions and spam; three strikes are a timeout | Listening to edits too, permissions and role hierarchy of a member, deleting, timeouts, a log, a sliding window | Message Content |
| [http-interactions](http-interactions/main.v) | Dice, coin flips and choices over HTTPS, without a gateway connection | `veyfert.server`, its setup in the Developer Portal, a button whose ID carries data | — |
| [temp-voice](temp-voice/main.v) | Join a hub channel to get a voice channel of your own, which you rename, limit or lock; it goes when it empties | Voice states and the cache of who is where, creating channels with permissions, moving members, a guard that leaves data for `run`, cleaning up after a restart | — |
| [i18n](i18n/main.v) | A bot in English, Spanish and French: its commands and its answers follow the language of each user | `Langs[T]` with a file per language, translated commands, options and choices, plurals, translated denials and errors | — |
| [plugin](plugin/main.v) | A maintenance mode for any bot, written as a plugin: one command, and everyone but the owner is refused | Writing a plugin (`info`, `setup`, `teardown`), a global guard for commands, buttons and modals, guard stages, a `SharedKey`, hooks, presence | — |
| [tested](tested/main.v) | Members give each other cookies, with a command, a button or a reaction | Its own `main_test.v` with `veyfert.testing`: commands, buttons and events checked without Discord, and how to lay out a bot to test it | — |
| [production](production/main.v) | A bot ready for a server: settings, shard ranges, metrics for Prometheus and a clean stop from which the next run resumes | Saved sessions, stopping on signals, `commands.observe` and `rest.observe`, a smaller cache, compression, error answers | — |
| [todo](todo/main.v) | Your own to-do list, only for you: add tasks in a form, check them in a menu, clear the ones done | A message redrawn with `ctx.update`, a menu with options already checked, a modal with several lines, state in a JSON file | — |
| [webhooks](webhooks/main.v) | `/say` talks as any character, with their name and picture, and a menu edits what they said | Webhooks: finding or creating one, executing it, editing its messages; an attachment option, a message menu that opens a modal | — |
| [birthdays](birthdays/main.v) | Members save their birthday, and the bot congratulates them that day; `/birthday next` shows the ones to come | The Scheduler plugin for a daily job that survives restarts, an enum option for the month, dates with leap years, state in a JSON file | — |
| [stats-channels](stats-channels/main.v) | Channels whose names show numbers of the server, such as "Members: 1,234" | The Scheduler plugin for a job every few minutes, member counts from Discord without privileged intents, renaming channels only when a number changes | — |
| [calculator](calculator/main.v) | `/calc` opens a calculator made of buttons, or answers a sum at once | Twenty buttons handled by one component with data in its ID, state kept in the text of the message, no memory in the bot | — |
| [rps](rps/main.v) | Rock, paper, scissors against the bot or another member, each one choosing in secret | A component collector that listens to anyone, ephemeral answers, stopping the collector early, editing the answer when it ends | — |
| [auto-thread](auto-thread/main.v) | Opens a thread for every message of the channels you choose, named after its first line | A listener without commands, threads from messages, kinds of messages | Message Content |
| [reaction-roles](reaction-roles/main.v) | Members take a role by reacting to a message, and leave it by taking the reaction back | Reaction events without the message in the cache, unicode and custom emojis, role hierarchy, subcommands that share state, a JSON file | — |
