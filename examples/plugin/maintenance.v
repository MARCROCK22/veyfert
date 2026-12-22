module main

import sync
import veyfert
import veyfert.discord

// The plugin: a maintenance mode for any bot. While it is on, the bot refuses every command,
// button and modal except from its owner, and its status says so. To share it among bots, move this file to a
// module of its own.

// MaintenanceState is the state of the plugin. Commands run on several threads, so a mutex guards it.
@[heap]
pub struct MaintenanceState {
mut:
	mu      &sync.Mutex = sync.new_mutex()
	reason  ?string // none while the bot works normally
	refused int
}

// reason returns why the bot is in maintenance; none when it is not.
pub fn (mut m MaintenanceState) reason() ?string {
	m.mu.lock()
	defer {
		m.mu.unlock()
	}
	return m.reason
}

fn (mut m MaintenanceState) set(reason ?string) {
	m.mu.lock()
	m.reason = reason
	m.mu.unlock()
}

// refuse returns the reason too, and counts the refusal.
fn (mut m MaintenanceState) refuse() ?string {
	m.mu.lock()
	defer {
		m.mu.unlock()
	}
	reason := m.reason or { return none }
	m.refused++
	return reason
}

fn (mut m MaintenanceState) refusals() int {
	m.mu.lock()
	defer {
		m.mu.unlock()
	}
	return m.refused
}

// mode_key is how the bot and other plugins reach the state, typed: `mode_key.get(c)`.
pub const mode_key = veyfert.SharedKey[&MaintenanceState]{'maintenance.mode'}

@[heap]
pub struct Maintenance {
mut:
	owner_id discord.Snowflake // by default, the owner of the application
}

pub fn (m &Maintenance) name() string {
	return 'maintenance'
}

// info declares the version, for the plugins that require this one. A plugin may also import other
// plugins here, and add the intents that it needs.
pub fn (m &Maintenance) info() veyfert.PluginInfo {
	return veyfert.PluginInfo{
		version: '1.0.0'
	}
}

// setup runs when the bot installs the plugin. Everything it registers is taken back if the plugin is
// torn down, or if setup fails.
pub fn (mut m Maintenance) setup(mut c veyfert.Client) ! {
	if m.owner_id.is_zero() {
		app := c.application.fetch()!
		m.owner_id = (app.owner or { return error('the application has no owner') }).id
	}
	mut mode := &MaintenanceState{}
	mode_key.set(mut c, mode, none)!
	guard := OpenOrOwner{
		mode:     mode
		owner_id: m.owner_id
	}
	c.commands.use(guard)
	c.components.use(guard)
	c.modals.use(guard)
	c.commands.add(SetMaintenance{
		mode:     mode
		owner_id: m.owner_id
	})
	c.hook(.client_close, fn [mut mode] (mut c veyfert.Client) ! {
		c.logger.info('maintenance: ${mode.refusals()} interactions were refused')
	})
}

// teardown runs when the bot stops. There is nothing left to close here.
pub fn (mut m Maintenance) teardown(mut _ veyfert.Client) ! {}

// OpenOrOwner is a guard for every command, button and menu of the bot.
struct OpenOrOwner {
	mode     &MaintenanceState
	owner_id discord.Snowflake
}

// stage makes it run before the checks of permissions, which would only confuse.
fn (g OpenOrOwner) stage() veyfert.GuardStage {
	return .before_permissions
}

fn (mut g OpenOrOwner) check(mut ctx veyfert.CommandContext) ! {
	g.pass(ctx.author().id)!
}

fn (mut g OpenOrOwner) check_handler(mut ctx veyfert.InteractionContext) ! {
	g.pass(ctx.author().id)!
}

fn (g OpenOrOwner) pass(user_id discord.Snowflake) ! {
	if user_id == g.owner_id {
		return
	}
	mut mode := g.mode
	if reason := mode.refuse() {
		return veyfert.deny('🛠️ The bot is in maintenance: ${reason}')
	}
}

@[veyfert.Declare(name: 'maintenance', description: 'Turns the maintenance mode on or off')]
struct SetMaintenance {
	mode     &MaintenanceState
	owner_id discord.Snowflake
mut:
	on     bool    @[veyfert.Desc: 'Whether to turn it on']
	reason ?string @[veyfert.Desc: 'What users read meanwhile'; veyfert.MaxLength: 200]
}

fn (s SetMaintenance) run(mut ctx veyfert.CommandContext) ! {
	if ctx.author().id != s.owner_id {
		ctx.write(content: 'Only the owner of the bot can do that.', ephemeral: true)!
		return
	}
	mut mode := s.mode
	mode.set(if s.on { ?string(s.reason or { 'back soon' }) } else { none })
	ctx.client.set_presence(if s.on {
		discord.Presence{
			status:     .dnd
			activities: [
				discord.Activity{
					name:  'custom'
					kind:  .custom
					state: '🛠️ In maintenance'
				},
			]
		}
	} else {
		discord.Presence{}
	})!
	ctx.write(content: 'Maintenance is ${if s.on { 'on' } else { 'off' }}.', ephemeral: true)!
}
