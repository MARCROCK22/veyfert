module veyfert

import veyfert.discord
import veyfert.rest

// The bot (1) has role 50; 2 owns guild 30. Roles, from the highest: 50 bot, 52 admin, 51 and 53
// helpers, @everyone.
const hierarchy_roles = '{"id":"30","name":"@everyone","permissions":"1024","position":0},{"id":"51","name":"helper","permissions":"0","position":1},{"id":"53","name":"newer","permissions":"0","position":1},{"id":"52","name":"admin","permissions":"8","position":2}'
const bot_role = '{"id":"50","name":"bot","permissions":"1099511627782","position":3}' // kick, ban, moderate

// Discord answers by path, and keeps the paths asked.
@[heap]
struct Discord {
mut:
	asked   []string
	answers map[string]string
}

fn (mut d Discord) send(req rest.HttpRequest) !rest.HttpResponse {
	path := req.url.all_after(rest.api_base).all_before('?')
	d.asked << path
	if path !in d.answers {
		return rest.HttpResponse{
			status: 404
			body:   '{"code":10007,"message":"Unknown Member"}'
		}
	}
	return rest.HttpResponse{
		status: 200
		body:   d.answers[path]
	}
}

fn sf(v u64) discord.Snowflake {
	return discord.Snowflake{v}
}

fn guild_client() (&Client, &Discord) {
	mut c := new_client(token: 'test')
	mut d := &Discord{}
	c.rest.transport = d
	c.user = discord.User{
		id: sf(1)
	}
	mut members := []string{}
	for id, roles in {
		'1':  '"50"'
		'2':  ''
		'7':  '"51"'
		'8':  '"52"'
		'9':  '"50"'
		'10': ''
	} {
		members << '{"user":{"id":"${id}","username":"u${id}"},"roles":[${roles}]}'
	}
	c.dispatch(0, 'RAW_GUILD_CREATE', '{"id":"30","name":"Test","owner_id":"2","member_count":6,"roles":[${hierarchy_roles},${bot_role}],"channels":[{"id":"40","type":0,"name":"general"}],"members":[${members.join(',')}]}')
	return c, d
}

// checks is what the four checks say of a member: manageable, bannable, kickable, moderatable.
fn checks(mut c Client, id u64, opts FetchOptions) ![]bool {
	return [c.members.manageable(sf(30), sf(id), opts)!, c.members.bannable(sf(30), sf(id), opts)!,
		c.members.kickable(sf(30), sf(id), opts)!, c.members.moderatable(sf(30), sf(id), opts)!]
}

fn test_the_bot_acts_on_the_members_below_it() ! {
	mut c, d := guild_client()
	assert checks(mut c, 7)! == [true, true, true, true]
	assert checks(mut c, 10)! == [true, true, true, true] // no role but @everyone
	assert checks(mut c, 8)! == [true, true, true, false] // nobody times out an administrator
	assert checks(mut c, 9)! == [false, false, false, false] // the same highest role
	assert checks(mut c, 2)! == [false, false, false, false] // the owner
	assert checks(mut c, 1)! == [false, false, false, false] // itself
	assert d.asked.len == 0, d.asked.str()
	if _ := c.members.manageable(sf(30), sf(99)) {
		assert false, '99 is not a member'
	}
}

fn test_the_checks_need_the_bots_permissions() ! {
	mut c, _ := guild_client()
	set_bot_permissions(mut c, .kick_members)
	assert checks(mut c, 7)! == [true, false, true, false]
	set_bot_permissions(mut c, .administrator)
	assert checks(mut c, 7)! == [true, true, true, true]
	assert checks(mut c, 9)! == [false, false, false, false] // the hierarchy is above administrators
	// @everyone counts too.
	set_bot_permissions(mut c, .send_messages)
	c.cache.store_role(sf(30), discord.Role{
		id:          sf(30)
		permissions: discord.Permissions.ban_members.wire()
	})
	assert checks(mut c, 7)! == [true, true, false, false]
}

fn set_bot_permissions(mut c Client, perms discord.Permissions) {
	c.cache.store_role(sf(30), discord.Role{
		id:          sf(50)
		position:    3
		permissions: perms.wire()
	})
}

fn test_a_bot_that_owns_the_server_acts_on_everyone() ! {
	mut c, _ := guild_client()
	c.user = discord.User{
		id: sf(2)
	}
	assert checks(mut c, 9)! == [true, true, true, true]
	assert checks(mut c, 8)! == [true, true, true, false]
	assert checks(mut c, 2)! == [false, false, false, false]
}

fn test_a_role_that_the_cache_lacks_is_asked_for() ! {
	mut c, mut d := guild_client()
	c.cache.store_member(sf(30), discord.Member{
		user:  discord.User{
			id: sf(7)
		}
		roles: [sf(51), sf(60)]
	})
	d.answers['/guilds/30/roles'] = '[${hierarchy_roles},${bot_role},{"id":"60","name":"boss","permissions":"0","position":9}]'
	assert !c.members.manageable(sf(30), sf(7))!
	assert d.asked == ['/guilds/30/roles']
	assert c.members.highest_role(sf(30), sf(7))!.name == 'boss'
	assert d.asked.len == 1 // the cache has it now
	// A role that Discord lacks too was deleted, so it does not count.
	c.cache.store_member(sf(30), discord.Member{
		user:  discord.User{
			id: sf(7)
		}
		roles: [sf(51), sf(61)]
	})
	assert c.members.manageable(sf(30), sf(7))!
	assert d.asked.len == 2
}

fn test_the_checks_work_without_a_cache() ! {
	mut c := new_client(token: 'test')
	mut d := &Discord{
		answers: {
			'/users/@me':           '{"id":"1","username":"bot"}'
			'/guilds/30':           '{"id":"30","name":"Test","owner_id":"2","roles":[${hierarchy_roles},${bot_role}]}'
			'/guilds/30/members/1': '{"user":{"id":"1","username":"bot"},"roles":["50"]}'
			'/guilds/30/members/7': '{"user":{"id":"7","username":"ana"},"roles":["51"]}'
			'/guilds/30/roles':     '[${hierarchy_roles},${bot_role}]'
		}
	}
	c.rest.transport = d
	assert c.members.bannable(sf(30), sf(7))!
	assert d.asked.len == 4 // not the roles: the guild brought them
	assert c.members.bannable(sf(30), sf(7), force: true)!
	assert d.asked.len == 8 && d.asked.last() == '/guilds/30/roles'
}

fn test_the_highest_role_breaks_ties_by_age() ! {
	mut c, _ := guild_client()
	assert c.members.highest_role(sf(30), sf(1))!.name == 'bot'
	assert c.members.highest_role(sf(30), sf(10))!.name == '@everyone'
	c.cache.store_member(sf(30), discord.Member{
		user:  discord.User{
			id: sf(7)
		}
		roles: [sf(53), sf(51)]
	})
	assert c.members.highest_role(sf(30), sf(7))!.name == 'helper'
	assert c.members.sort_roles(sf(30), sf(7))!.map(it.name) == ['helper', 'newer']
}

fn context_in(mut c Client, guild_id ?discord.Snowflake) &CommandContext {
	return &CommandContext{
		client:      c
		interaction: discord.Interaction{
			guild_id:   guild_id
			channel_id: sf(40)
			user:       discord.User{
				id: sf(7)
			}
		}
	}
}

fn test_a_context_reaches_its_server_channel_and_members() ! {
	mut c, mut d := guild_client()
	mut ctx := context_in(mut c, sf(30))
	assert ctx.in_guild()
	assert ctx.guild()!.name == 'Test'
	assert ctx.channel()!.name or { '' } == 'general'
	assert (ctx.me()!.user or { discord.User{} }).username == 'u1'
	assert (ctx.fetch_member()!.user or { discord.User{} }).username == 'u7'
	assert d.asked.len == 0
	d.answers['/guilds/30'] = '{"id":"30","name":"Renamed","owner_id":"2"}'
	assert ctx.guild(force: true)!.name == 'Renamed'
	assert d.asked == ['/guilds/30']
}

fn test_a_context_in_a_direct_message_has_no_server() ! {
	mut c, mut d := guild_client()
	mut ctx := context_in(mut c, none)
	assert !ctx.in_guild()
	if _ := ctx.guild() {
		assert false, 'a direct message has no server'
	}
	if _ := ctx.me() {
		assert false, 'a direct message has no members'
	}
	if _ := ctx.fetch_member() {
		assert false, 'a direct message has no members'
	}
	assert d.asked.len == 0
	assert ctx.channel()!.id == sf(40)
}

fn test_channels_are_asked_for_when_a_request_brought_the_guild() ! {
	mut c := new_client(token: 'test')
	mut d := &Discord{
		answers: {
			'/guilds/30':          '{"id":"30","name":"Test","owner_id":"2"}'
			'/guilds/30/channels': '[{"id":"40","type":0,"name":"general"},{"id":"41","type":2,"name":"Voice"}]'
			'/channels/40':        '{"id":"40","type":0,"guild_id":"30","name":"general"}'
		}
	}
	c.rest.transport = d
	c.guilds.fetch(sf(30))!
	c.channels.fetch(sf(40))!
	assert c.channels.list(sf(30))!.len == 2 // not only the one in the cache
	assert d.asked == ['/guilds/30', '/channels/40', '/guilds/30/channels']
}
