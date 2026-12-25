# Changelog

Breaking changes say what to change. See the deprecation policy in the README.

## 0.1.0 (unreleased)

Layout: the framework is `veyfert`, on top of `veyfert.discord` (types, events, components),
`veyfert.rest` (HTTP, rate limits) with `veyfert.rest.api` (generated endpoints) and
`veyfert.cache`; official plugins are in `veyfert.plugins`, and `veyfert.formatter` writes
Discord's markdown. Bots import `veyfert` and `veyfert.discord`. Message and member actions are on
the shorters: `c.messages.reply(msg, ...)` and `c.members.ban(guild_id, user_id, ...)`.

First version: the gateway with sharding, resuming and zlib or zstd-stream compression; REST
with rate limits and generated endpoints; commands, subcommands, context menus, autocomplete,
guards and hooks; components v1 and v2 and modals; the cache and shorters; prefix commands;
languages; plugins; interactions over HTTP (`veyfert.server`); and `veyfert.testing`.

### Seyfert parity

What Seyfert has and the first version lacked (docs/PLAN.md, phase 8):

- **Shorters:** 128 more methods, and `c.application`, `c.monetization`, `c.interactions`,
  `c.invites`, `c.soundboard`, `c.stages`, `c.templates` and `c.voice_states`, with
  `c.guilds.audit`, `onboarding`, `welcome`, `widget`, `moderation`, `events` and `stickers`.
- **Events:** typed payloads for the 42 gateway events that only raw listeners saw, and
  `c.request_soundboard_sounds` (opcode 31).
- **Commands:** entry point commands (`@[EntryPoint]`, `@[AppHandler]`,
  `ctx.launch_activity()`); the hooks `on_before_options`, `on_before_guards`, `on_after_run`,
  `on_permissions_fail` and `on_internal_error`; `check_options`; and `c.commands.args_parser`
  for prefix commands.
- **Components:** `@[CustomIdRegex]` routes, a `filter` method that passes an interaction on,
  `ctx.modal(form, custom_id:)`, guards and hooks on handlers, `c.collect[T]` and
  `ctx.collect_components`, and `discord.file_from_base64`.
- **Utilities:** `veyfert.formatter`; the CDN URL of every image Discord serves; `mention()`,
  `url()`, `display_name()`, `tag()`, `Snowflake.created_at()`, `Snowflake.is_zero()`,
  `discord.colors`, `parse_color`, `rgb` and `parse_emoji`.
- **Cache:** `cache.Adapter`, with `MemoryAdapter`, `LimitedMemoryAdapter` and the conformance
  suite `check_adapter`, as a second level behind the in-memory cache (`cache.Options.adapter`).
- **Plugins:** `info() PluginInfo` (version, imports, semver requirements, intents), `c.hook`,
  `SharedKey[T]`, `c.wrap_guards`, `c.wrap_autocomplete`, `PluginError` and `PluginErrors`;
  what a plugin registers is taken back when it is torn down or its setup fails.
- **REST:** the generator skips nothing in Discord's spec: multipart endpoints, array query
  parameters, and the string enums as constants.
- **Gateway:** automatic resharding (`ClientOptions.resharding`).
- **Documentation:** `docs/` has a page per part, with examples that CI builds.

### Changes

- `MessageOptions.attachments` (`?[]discord.AttachmentRef`) lists the attachments an edit keeps;
  `[]` lets `files` replace them in every kind of edit, so the old ones cannot pile up (#4).
  `discord.File.description` sets a file's alt text.
- `run` waits for the events already queued before the `client_close` hooks and the plugins'
  teardown, and returns the teardown failures, which it used to log.
- `ctx.replied()` and `ctx.deferred()` tell whether the interaction was answered, and
  `ctx.reply_error(opts MessageOptions)!` is public: replacements of the default hooks answer as
  the defaults do (#5).
- `stop` closes the shards so that their sessions stay resumable: `save_sessions` and
  `ClientOptions.sessions` now resume them on the next start. Until they expire, Discord shows
  the bot online.
- Guard denials can be translated: `GuardStop` has `key` and `args`, `deny_key(key, args,
  reason)` sets them, the built-in guards use them (`cooldown` with `seconds`,
  `missing_permissions`, `guild_only`), and `on_guard_stop(mut ctx, stop GuardStop)` gets the
  whole denial, as a method or in `c.commands.defaults` (#6).
- `cooldown_in(store, name, uses, per)` counts a cooldown's uses in a `CooldownStore`, such as
  one in Redis that the bot's processes share; `memory_cooldown_store()` is the default (#6).
- `Plugin` is unchanged, but installing a second plugin with a name that is taken fails.
- `ShardSession` has the shard count, `total`, and a saved session resumes only under the same
  count; sessions without it, as saved by older versions, identify again (#1).
- `veyfert.testing`'s payloads give the bot every permission in the channel, so commands with
  `@[BotPerms]` run in tests. `testing.From`, the last argument of every payload builder, sets
  who sends a payload, their roles and the permissions involved, and `autocomplete_interaction`
  and `message_menu` build the two payloads that were missing.
- `ClientOptions.resume_through_gateway_url` makes resumes connect to `gateway_url`, such as a
  proxy or TLS terminator, instead of READY's `resume_gateway_url` (#3).
- Prefix commands check the permissions before they read their arguments, which may take requests.
  `on_before_options` therefore runs before a prefix command's arguments are known, and command
  observers also hear of the prefix commands whose arguments were wrong.
- `@[Guilds]` on an entry point command panics at registration: Discord only has it globally.
- Discord's components of December 2026: `discord.collapsible`, `overflow_menu` with `menu_item`,
  `color_picker`, and `size` on `thumbnail`. `Component.items` and `Component.default` hold
  different types depending on the component, so they are now `?RawJson`: build components with the
  functions of `veyfert.discord`.
- A modal's fields take every input of Discord: selects of `discord.User`, `Member`, `Role`,
  `Channel` and `Mentionable`, `discord.Attachment` uploads, lists for several values, `bool`
  checkboxes, `discord.Color`, and `@[Radio]` and `@[Checkboxes]` for enums. A modal whose field has
  another type no longer compiles.
- `@[FileTypes: 'image,.pdf']` limits the files of an attachment option or of a modal's upload.
- `veyfert.rest.api` comes from Discord's spec of 2026-12-17, which renamed `ApplicationFormPartial`
  to `ApplicationUpdateFormPartial`.
- Guards have stages: a method `stage() GuardStage` runs a guard before the permission checks or
  before the options are read, and `cooldown(...).at(.before_options)` moves a built-in one. Guards
  without one run where they did, right before `run`.
- Discord's numbers are enums (`discord/types.v`), in the models, the options of the shorters and
  `veyfert.rest.api`: `channel.kind == .guild_voice` instead of `channel.kind == 2`, and
  `kind: .private_thread` instead of `kind: 12`. `int(channel.kind)` is still the number, and one
  that Discord adds later is kept. This changes the type of `Interaction.kind`, `Channel.kind`,
  `Message.kind`, `Overwrite.kind`, `PrefixOption.kind`, `SelectMenuOptions.channel_types` and the
  like, the `kind` of `c.interactions.reply`, the `owner_type` of
  `c.application.create_test_entitlement`, and what `discord.channel_type` and
  `testing.Gateway.received` return.
- `rest.DiscordError.error_code` is a `rest.ErrorCode`: `err.error_code == .missing_permissions`.
- Update and delete events have `old`, what the cache had before: the content of a deleted message,
  a member's previous roles, the channel a user left (#13). `discord.VoiceStateUpdate` is the voice
  event with it; `discord.VoiceState` still works without.
- `cache.presence()`, `Guild.presences` and `MembersChunk.presences` give a
  `discord.MemberPresence`; `PresenceUpdate` is the event, with the same fields and `old`.
- The shorters that edit or delete leave the cache to the gateway event when it will come, so that
  `old` is right for the bot's own changes. Right after an edit, use what the shorter returns.
- The models have the 144 fields of Discord's documentation that they lacked (#14): the message a
  message replies to, forwards, reactions, polls, threads and the interaction behind it; a forum's
  tags; a role's gradient and what it belongs to; alt texts; where an interaction ran and what its
  user bought; a server's tag and a user's nameplate; the images and times of an activity. The ones
  left out are in [docs/models.md](docs/models.md#what-is-left-out).
- `Message.mentions` is a `[]discord.MentionedUser`, the user with their `member`: `mention.User` is
  the plain user. `discord.Media` has more fields, so write `discord.Media{ url: '…' }` with the name.
- Modals with choices known only when they open (#15): a `string` with `@[Select]` or `@[Radio]`, or a
  `[]string`, gets its options from `ctx.modal(form, choices: {...})`. `@[TextDisplay: '...']` shows
  a text above an input, and `texts: {...}` changes it. `ctx.wait_for_modal` takes them too.
- `ctx.open_modal` opens a modal built by hand. A struct with `@[CustomId]` or `@[CustomIdRegex]` and
  `submit` handles it, or `ctx.wait_for_submission` waits for it, and `ctx.value`, `ctx.read[T]` and
  `ctx.inputs` read what was sent.
- Discord's bitfields are flag enums (#16): `msg.flags.has(.ephemeral)` instead of
  `msg.flags & 64 != 0`, and `flags: .suppress_embeds` instead of
  `flags: discord.message_flag_suppress_embeds`, whose four constants are gone. It changes the type
  of every `flags` in the models, `User.public_flags`, `Guild.system_channel_flags`, and the same
  options of the shorters; `int(msg.flags)` is still the number. `ThreadMember.flags`, which Discord
  does not document, is an `int` as before.
- `is_spoiler` blurs a `discord.File`, or a kept attachment with `discord.AttachmentRef`, and
  `attachment.is_spoiler()` tells (#16).
- `channel.is_obfuscated()` tells the channels that the bot cannot view, which the gateway now sends as
  `___hidden___`. `cache.permissions` gives none for them, because their overwrites are hidden (#16).
- The CDN helpers take `format: 'avif'`. An animated image asked as `webp` or `avif` is now animated;
  `force_static: true` keeps it still, and keeps the format too (#16).
- `Message.actor`, `Embed.audio`, `discord.ContentScan` in the media of components, and `flags` in
  `ChannelOptions` and `MemberOptions` (#16).
- `c.members.manageable`, `bannable`, `kickable` and `moderatable` tell whether the bot can act on a
  member, by the role hierarchy and its permissions. `c.members.highest_role` and `role.is_above`
  compare two members; `sort_roles` now breaks ties as Discord does, the older role first.
- `ctx.guild()`, `ctx.channel()`, `ctx.me()` and `ctx.fetch_member()` read the cache, or ask Discord,
  and `ctx.in_guild()` tells whether there is a server, in every interaction context.
- With V 0.5.3, registering a struct whose name V mixes up with another type's, such as `Config` or
  `Ban`, ends the program with a message that says which one to rename. The bot used to start, and end
  when a user ran the command. V's master takes those names.
- `c.messages.forward(message, channel_id)` forwards a message.
- `veyfert.testing`: `user_menu`, and `command_with`, whose options (`user_option`, `role_option`,
  `channel_option`, `attachment_option`, `value_option`, `sub_option`, `group_option`) bring what they
  point to, so that no test writes `resolved` by hand.
- `c.shard_latency(id)` is one shard's heartbeat round trip, none when this process does not
  run it, and `c.shard_total()` is the bot's shard count (#2).

### Fixes

- `c.channels.list` asks Discord when the guild came from a request (`c.guilds.fetch`) and not from the
  gateway. It gave the few channels the cache had, or none, as in bots that only use REST or HTTP.
- An interaction goes to one `wait_for_modal`, `wait_for_component`, `wait_for_submission` or
  collection, the last that started. A modal that was closed and opened again gave its submission to
  both waits, and the second answer failed.
- `on_raw` and `on[T]` also see the interactions that a wait or a collection takes.
- Edits and followups of different interactions no longer wait for each other: the rate limiter
  counted them as one webhook, though Discord limits each interaction's token apart.
- The rate limiter drops the buckets nobody uses; it kept two per interaction for as long as the
  bot ran.
- `upload_commands(guild_id:)` leaves the entry point command out, which Discord rejects there.
- The comment of `Subscription.status` had two of its values swapped: 1 is inactive and 2 is ending.
  `discord.SubscriptionStatus` has them right.
- `commands.localize` translates the commands for a language's aliases too, such as `es-419`, as Seyfert
  does; only the answers were in the user's language.
- A shard's latency is no longer 0 on Windows when the acknowledgement takes less than 1 ms.
- `Channel.permissions`, in resolved channels, are those of the user who ran the command; the new
  `app_permissions` are the bot's.
