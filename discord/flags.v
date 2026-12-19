module discord

// Discord's bitfields. The values are bit positions, `has` tells whether a flag is set, `|` joins
// several, and the bits that Discord adds later are kept.

// MessageFlags is the bitfield of a message. Only `suppress_embeds`, `suppress_notifications`,
// `voice_message`, `ephemeral` and `components_v2` can be sent, and veyfert sets the last two for
// you.
@[flag; json_as_number]
pub enum MessageFlags {
	crossposted  // published to the channels that follow this one
	is_crosspost // it comes from a channel that this one follows
	suppress_embeds
	source_message_deleted // the original of a crosspost was deleted
	urgent
	has_thread
	ephemeral
	loading // the bot is "thinking"
	failed_to_mention_some_roles_in_thread
	suppress_notifications = 12
	voice_message
	has_snapshot // it is forwarded
	components_v2
}

@[flag; json_as_number]
pub enum AttachmentFlags {
	clip      // of a stream
	thumbnail // of a post in a media channel
	remix
	spoiler
	explicit_content // the last four come from Discord's scan of the file
	animated
	gore_content
	self_harm_content
}

@[flag; json_as_number]
pub enum EmbedFlags {
	explicit_content = 4 // found by Discord's scan of the media, like the last two
	content_inventory_entry // the fallback of a reply to an activity card
	gore_content
	self_harm_content
}

// MediaFlags is the bitfield of an image or video. `Media.is_animated` reads both flags.
@[flag; json_as_number]
pub enum MediaFlags {
	animated // in components
	embed_animated = 5 // in embeds
}

// ContentScanFlags is what Discord's scan found in the media of a component.
@[flag; json_as_number]
pub enum ContentScanFlags {
	explicit_content
	gore_content
	self_harm_content
}

@[flag; json_as_number]
pub enum ChannelFlags {
	pinned                      = 1 // a post pinned in its forum
	require_tag                 = 4 // the posts of this forum need a tag
	hide_media_download_options = 15 // media channels
	obfuscated                  = 17 // the bot cannot view it; see `Channel.is_obfuscated`
	spoiler_channel             = 21 // users have to accept before they see it
}

@[flag; json_as_number]
pub enum UserFlags {
	staff
	partner
	hypesquad
	bug_hunter_level_1
	hypesquad_bravery  = 6
	hypesquad_brilliance
	hypesquad_balance
	premium_early_supporter
	team_pseudo_user // the user is a team
	bug_hunter_level_2 = 14
	verified_bot       = 16
	verified_developer
	certified_moderator
	bot_http_interactions // a bot without a gateway connection
}

@[flag; json_as_number]
pub enum MemberFlags {
	did_rejoin
	completed_onboarding
	bypasses_verification // the only one that a bot can change
	started_onboarding
	guest // they can only use the voice channel they were invited to
	started_home_actions
	completed_home_actions
	automod_quarantined_username
	dm_settings_upsell_acknowledged = 9
	automod_quarantined_guild_tag
}

@[flag; json_as_number]
pub enum RoleFlags {
	in_prompt // members can pick it in the onboarding
}

// SystemChannelFlags turns off the messages that Discord writes in a guild's system channel.
@[flag; json_as_number]
pub enum SystemChannelFlags {
	suppress_join_notifications
	suppress_premium_subscriptions
	suppress_guild_reminder_notifications
	suppress_join_notification_replies
	suppress_role_subscription_purchase_notifications
	suppress_role_subscription_purchase_notification_replies
}

@[flag; json_as_number]
pub enum ApplicationFlags {
	auto_moderation_rule_create_badge = 6
	gateway_presence                  = 12 // the intents of a bot in 100 servers or more
	gateway_presence_limited // and, with `_limited`, of a bot in fewer
	gateway_guild_members
	gateway_guild_members_limited
	verification_pending_guild_limit
	embedded
	gateway_message_content
	gateway_message_content_limited
	application_command_badge         = 23
}

@[flag; json_as_number]
pub enum ActivityFlags {
	instance
	join
	spectate
	join_request
	sync
	play
	party_privacy_friends
	party_privacy_voice_channel
	embedded
}

@[flag; json_as_number]
pub enum InviteFlags {
	guest // to a voice channel, without joining the guild
}

@[flag; json_as_number]
pub enum SkuFlags {
	available          = 2
	guild_subscription = 7
	user_subscription
}

// is_spoiler tells whether the file is blurred until someone clicks it.
pub fn (a Attachment) is_spoiler() bool {
	return a.flags.has(.spoiler)
}

// is_obfuscated tells whether the bot cannot view this channel. The gateway sends such channels
// with the name `___hidden___` and one overwrite, and only `id`, `kind`, `position` and `parent_id`
// are true. A CHANNEL_UPDATE brings the rest when the bot can view it.
pub fn (c Channel) is_obfuscated() bool {
	return c.flags.has(.obfuscated)
}

// is_animated tells whether the image moves, in an embed or in a component.
pub fn (m Media) is_animated() bool {
	flags := m.flags or { return false }
	return flags.has(.animated | .embed_animated)
}
