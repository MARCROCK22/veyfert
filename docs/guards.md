# Guards

A guard decides whether a command runs: Seyfert's middlewares. It is a field of the command
whose type has `check(mut ctx veyfert.CommandContext) !`. It runs before `run`, and `run` sees
the state it leaves.

```v
import os
import time
import veyfert
import veyfert.discord

// OwnerOnly lets one user through.
struct OwnerOnly {
	owner discord.Snowflake
}

fn (mut g OwnerOnly) check(mut ctx veyfert.CommandContext) ! {
	if ctx.author().id != g.owner {
		return veyfert.deny('Only the owner can do that.')
	}
}

// Quota leaves what it found for `run`.
struct Quota {
mut:
	left int
}

fn (mut q Quota) check(mut ctx veyfert.CommandContext) ! {
	q.left = 2 // look it up in a database
	if q.left == 0 {
		return veyfert.stop() // ends the command without a word
	}
}

@[veyfert.Declare(name: 'deploy', description: 'Deploys the site')]
struct Deploy {
mut:
	cd    veyfert.Cooldown           = veyfert.cooldown(2, time.minute)
	perms veyfert.RequirePermissions = veyfert.require_permissions(.manage_guild)
	quota Quota
}

fn (d Deploy) run(mut ctx veyfert.CommandContext) ! {
	ctx.write(content: 'Deploying. ${d.quota.left} deploys left today, ${d.cd.remaining} this minute.')!
}

fn (d Deploy) on_guard_error(mut ctx veyfert.CommandContext, reason string) ! {
	ctx.write(content: 'No: ${reason}', ephemeral: true)!
}

// StaffOnly guards components and modals.
struct StaffOnly {
	role discord.Snowflake
}

fn (mut g StaffOnly) check_handler(mut ctx veyfert.InteractionContext) ! {
	member := ctx.member() or { return veyfert.deny('Only in servers.') }
	if g.role !in member.roles {
		return veyfert.deny('Staff only.')
	}
}

fn main() {
	mut bot := veyfert.new_client(token: os.getenv('DISCORD_TOKEN'))
	owner := discord.Snowflake.parse(os.getenv('OWNER_ID')) or { discord.Snowflake{} }
	// A global guard runs before every command.
	bot.commands.use(OwnerOnly{owner})
	bot.components.use(StaffOnly{discord.Snowflake{1234}})
	bot.commands.add(Deploy{})
	bot.upload_commands()!
	bot.run()!
}
```

## Writing a guard

A guard is any type with `check(mut ctx veyfert.CommandContext) !`:

- Return nothing to let the command go on.
- `return veyfert.deny('reason')` stops it and tells the user: the command's
  `on_guard_error(mut ctx, reason string) !` answers, or the client's default, an ephemeral
  message with the reason.
- `return veyfert.deny_key('key', {'name': 'value'}, 'reason')` denies too, with a key and
  arguments a bot can translate; see [Translating denials](#translating-denials).
- `return veyfert.stop()` stops it silently.
- Any other error stops it as a failure of the command: `on_run_error` gets it.

A guard may keep state for `run` in its fields, as `Quota` does: each interaction gets a fresh
copy of the command, so its guards' state is its own. State that must outlive one interaction
lives behind a reference, as `Cooldown` keeps its uses.

## Where guards go

- A field of the command: it runs before `run`.
- A field of a group: it runs before each subcommand of the group.
- `bot.commands.use(guard)`: before every command, ahead of the others.

Within a stage, the order is: the global guards, the groups' guards from the outermost in, then the
command's own, in field order. The first one that stops wins.

## Stages

A guard runs right before `run` unless it names another stage:

| `veyfert.GuardStage` | Runs | For |
|---|---|---|
| `.before_permissions` | Before everything else | Bans and maintenance modes, which should not explain permissions first |
| `.before_options` | Once the permissions passed, before the options are read | Checks that save the requests a prefix command's users and channels may take |
| `.after_options` | After `check_options` and `on_before_guards` | Everything else; the default |

A guard of your own names it with a method, and the built-in ones with `at`:

```v
// NotBanned stops banned users before the bot says anything about permissions.
struct NotBanned {
	banned []discord.Snowflake
}

fn (g NotBanned) stage() veyfert.GuardStage {
	return .before_permissions
}

fn (mut g NotBanned) check(mut ctx veyfert.CommandContext) ! {
	if ctx.author().id in g.banned {
		return veyfert.stop()
	}
}
```

```v
@[veyfert.Declare(name: 'deploy', description: 'Deploys the site')]
struct Deploy {
mut:
	// Uses with missing options count too.
	cd veyfert.Cooldown = veyfert.cooldown(2, time.minute).at(.before_options)
}
```

The options are still empty in the first two stages. The state a guard leaves there reaches `run` as
well.

## Built-in guards

| Guard | What it checks |
|---|---|
| `veyfert.cooldown(uses, per)` | Each user runs the command `uses` times per `per`; `remaining` says how many are left |
| `veyfert.cooldown_in(store, name, uses, per)` | The same, counted in a `CooldownStore`; see [Cooldowns across processes](#cooldowns-across-processes) |
| `veyfert.require_permissions(perms)` | The member has these permissions in the channel (administrators pass); in DMs it denies |

Their denials have keys: `cooldown` with the argument `seconds`, `missing_permissions` with
`permissions`, and `guild_only`.

`discord.Permissions` is a flag enum: `.manage_guild | .kick_members`.

## Translating denials

A `veyfert.GuardStop` has the `reason`, in English, and a `key` with `args` for a bot that
answers in the user's language. `on_guard_stop(mut ctx, stop veyfert.GuardStop) !` gets the
whole denial: a method of the command, or `bot.commands.defaults.on_guard_stop` for every
command. The default passes the reason to `on_guard_error`, so a bot that only replaces
`on_guard_error` keeps working.

```v
bot.commands.defaults.on_guard_stop = fn (mut ctx veyfert.CommandContext, stop veyfert.GuardStop) ! {
	text := match stop.key {
		'cooldown' { 'Espera ${stop.args['seconds']} s.' }
		'guild_only' { 'Solo en servidores.' }
		else { stop.reason }
	}
	ctx.write(content: text, ephemeral: true)!
}
```

A command or handler that has both methods gets `on_guard_stop`. A guard of your own denies with
a key through `veyfert.deny_key`; with `reason` '' the key is the reason.

## Cooldowns across processes

`veyfert.cooldown` counts uses in the process, so a bot running in several processes gives each
user one allowance per process. `veyfert.cooldown_in(store, name, uses, per)` counts them in a
`veyfert.CooldownStore`, under the key `<name>:<user ID>`; with `name` '' it is the command's
path. A store has one method, called from several threads at once:

```v
// hit counts a use of `key` when fewer than `uses` were counted in the last `per`.
fn (mut s RedisStore) hit(key string, uses int, per time.Duration) !veyfert.CooldownHit {
	// INCR the key and set its expiry to `per` on the first use; the expiry left is the wait.
	count, ttl := s.incr_with_expiry('cooldown:${key}', per)!
	if count > uses {
		return veyfert.CooldownHit{
			retry_after: ttl
		}
	}
	return veyfert.CooldownHit{
		allowed:   true
		remaining: uses - count
	}
}
```

```v
@[veyfert.Declare(name: 'deploy', description: 'Deploys the site')]
struct Deploy {
mut:
	cd veyfert.Cooldown = veyfert.cooldown_in(redis_store, 'deploy', 2, time.minute)
}
```

`veyfert.memory_cooldown_store()` is the store `cooldown` uses, in a sliding window; one can be
shared by several commands that should count together. A store that fails makes the command
fail, through `on_run_error`.

## Guards for components and modals

Component and modal handlers have guards too: a field whose type has
`check_handler(mut ctx veyfert.InteractionContext) !`, as `StaffOnly`. `bot.components.use(g)`
and `bot.modals.use(g)` add one to every handler. Their guards have stages too: a modal's fields are
its options, and a component has none, so its stages only order its guards. Handlers have `on_before_guards`,
`on_guard_stop`, `on_guard_error`, `on_after_run` and `on_internal_error` hooks, as commands
do. A bot that translates every handler's denials can do it in `bot.wrap_guards`, which sees
the `GuardStop` a guard returns and the interaction's locale.

## Wrapping guards

`bot.wrap_guards(fn (mut ctx veyfert.InteractionContext, guard string, next fn () !) !)` runs
around every guard, of commands, components and modals, with the guard's type name. It calls
`next` to run the guard, or returns without calling it to let the interaction pass, and may time
the guard or change its error. Plugins use it for tracing; see
[plugins.md](plugins.md#wrapping-guards-and-autocomplete).

```v
bot.wrap_guards(fn (mut ctx veyfert.InteractionContext, guard string, next fn () !) ! {
	started := time.now()
	defer {
		println('${guard} took ${time.since(started)}')
	}
	next()!
})
```
