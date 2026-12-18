module veyfert

import sync
import time
import veyfert.discord

// Guard runs before a command: a field of a guard type runs before `run`
// (and before each subcommand), and its state after `check` is there for `run`.
pub interface Guard {
mut:
	check(mut ctx CommandContext) !
}

// GuardStage is when a guard runs. A guard says it with a method `stage() GuardStage`, and
// `cooldown` and `require_permissions` with `at(stage)`; without one it runs after the options.
pub enum GuardStage {
	before_permissions // before anything else, even the permission checks
	before_options     // once the permissions passed, before the options are read
	after_options      // right before `run`
}

// guard_stage asks a guard, of either kind, for its stage.
fn guard_stage[G](g G) GuardStage {
	$for m in G.methods {
		$if m.name == 'stage' {
			mut guard := g
			return guard.stage()
		}
	}
	return .after_options
}

// GuardStop ends a command before it runs. With no reason and no key it stops silently;
// otherwise it goes to the user, through on_guard_stop or on_guard_error when the command or
// the client defines one. `key` and `args` name the denial for bots that translate it, such as
// 'cooldown' with {'seconds': '12'}; `reason` is the text in English.
pub struct GuardStop {
	Error
pub:
	reason string
	key    string
	args   map[string]string
}

pub fn (e GuardStop) msg() string {
	return if e.reason != '' {
		e.reason
	} else if e.key != '' {
		e.key
	} else {
		'stopped by a guard'
	}
}

// silent tells whether the stop says nothing to the user: `stop()`.
pub fn (e GuardStop) silent() bool {
	return e.reason == '' && e.key == ''
}

pub fn stop() IError {
	return GuardStop{}
}

pub fn deny(reason string) IError {
	return GuardStop{
		reason: reason
	}
}

// deny_key denies with a key and arguments a bot can translate, and `reason` for the bots that
// do not: `deny_key('cooldown', {'seconds': '12'}, 'Slow down: try again in 12 s.')`. With
// `reason` '' the key is the reason.
pub fn deny_key(key string, args map[string]string, reason string) IError {
	return GuardStop{
		reason: if reason != '' { reason } else { key }
		key:    key
		args:   args
	}
}

// CooldownHit is what a CooldownStore answers for one use.
pub struct CooldownHit {
pub:
	allowed     bool          // the use fits in the window, and was counted
	remaining   int           // when allowed: the uses left in the window
	retry_after time.Duration // when not allowed: how long until a use frees up
}

// CooldownStore counts a cooldown's uses. `hit` counts a use of `key` when fewer than `uses`
// were counted in the last `per`, and says whether it did. The default keeps them in this
// process; a store in a database, such as Redis, shares them among the bot's processes.
pub interface CooldownStore {
mut:
	hit(key string, uses int, per time.Duration) !CooldownHit
}

// memory_cooldown_store keeps uses in this process, in a sliding window. Cooldowns made with
// `cooldown` have one each; one store can also be shared by several `cooldown_in`.
pub fn memory_cooldown_store() CooldownStore {
	return &CooldownState{}
}

@[heap]
struct CooldownState {
mut:
	mu   &sync.Mutex = sync.new_mutex()
	uses map[string][]i64 // key -> unix milliseconds of recent uses
}

pub fn (mut st CooldownState) hit(key string, uses int, per time.Duration) !CooldownHit {
	now := time.now().unix_milli()
	window := per.milliseconds()
	st.mu.lock()
	defer {
		st.mu.unlock()
	}
	recent := (st.uses[key] or { []i64{} }).filter(now - it < window)
	if recent.len >= uses {
		st.uses[key] = recent
		return CooldownHit{
			retry_after: (recent[0] + window - now) * time.millisecond
		}
	}
	mut next := recent.clone()
	next << now
	st.uses[key] = next
	return CooldownHit{
		allowed:   true
		remaining: uses - next.len
	}
}

// Cooldown lets each user run a command `uses` times per `per`. A denial has the key
// 'cooldown' and the argument 'seconds'.
pub struct Cooldown {
	uses  int
	per   time.Duration
	state &CooldownState = unsafe { nil }
	store ?CooldownStore
	name  string
	when  GuardStage = .after_options
pub mut:
	remaining int // after `check`: the runs this user has left in the window
}

pub fn cooldown(uses int, per time.Duration) Cooldown {
	return Cooldown{
		uses:  uses
		per:   per
		state: &CooldownState{}
	}
}

// cooldown_in is a cooldown whose uses `store` counts, under the key '<name>:<user ID>'. With
// `name` '' it is the command's path, such as 'config mod ban', so each command counts apart.
pub fn cooldown_in(store CooldownStore, name string, uses int, per time.Duration) Cooldown {
	return Cooldown{
		uses:  uses
		per:   per
		store: store
		name:  name
	}
}

// at moves the check to another stage: at `.before_options`, uses with wrong options count too.
pub fn (c Cooldown) at(stage GuardStage) Cooldown {
	return Cooldown{
		...c
		when: stage
	}
}

pub fn (c Cooldown) stage() GuardStage {
	return c.when
}

pub fn (mut c Cooldown) check(mut ctx CommandContext) ! {
	user := ctx.author().id.str()
	mut hit := CooldownHit{}
	if store := c.store {
		mut st := store
		name := if c.name != '' { c.name } else { ctx.path }
		hit = st.hit('${name}:${user}', c.uses, c.per)!
	} else {
		mut st := c.state
		hit = st.hit(user, c.uses, c.per)!
	}
	if !hit.allowed {
		seconds := (hit.retry_after.milliseconds() + 999) / 1000
		return deny_key('cooldown', {
			'seconds': seconds.str()
		}, 'Slow down: try again in ${seconds} s.')
	}
	c.remaining = hit.remaining
}

// RequirePermissions stops members who lack these permissions in the channel. Its denials have
// the key 'missing_permissions', with the argument 'permissions', or 'guild_only' in DMs.
pub struct RequirePermissions {
	when GuardStage = .after_options
pub:
	perms discord.Permissions
}

pub fn require_permissions(perms discord.Permissions) RequirePermissions {
	return RequirePermissions{
		perms: perms
	}
}

// at moves the check to another stage, such as `.before_options`.
pub fn (r RequirePermissions) at(stage GuardStage) RequirePermissions {
	return RequirePermissions{
		...r
		when: stage
	}
}

pub fn (r RequirePermissions) stage() GuardStage {
	return r.when
}

pub fn (mut r RequirePermissions) check(mut ctx CommandContext) ! {
	member := ctx.interaction.member or {
		return deny_key('guild_only', {}, 'This command only works in servers.')
	}
	have := discord.Permissions.parse(member.permissions or { '0' })
	if !have.has(.administrator) && !have.all(r.perms) {
		return deny_key('missing_permissions', {
			'permissions': r.perms.names()
		}, 'You need these permissions: ${r.perms.names()}.')
	}
}
