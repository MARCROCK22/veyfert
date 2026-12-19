module discord

// The numbers Discord uses for types, states and codes, with Discord's names. They travel as
// numbers, and a number that Discord adds later is kept: it equals none of the names, so give a
// `match` on them an `else`.

@[json_as_number]
pub enum ChannelType {
	guild_text          = 0
	dm                  = 1
	guild_voice         = 2
	group_dm            = 3
	guild_category      = 4
	guild_announcement  = 5
	announcement_thread = 10
	public_thread       = 11
	private_thread      = 12
	guild_stage_voice   = 13
	guild_directory     = 14
	guild_forum         = 15
	guild_media         = 16
}

// channel_type reads a channel type by name, such as 'guild_text', or by number.
pub fn channel_type(name string) ?ChannelType {
	if name.is_int() {
		return unsafe { ChannelType(name.int()) }
	}
	return ChannelType.from_string(name)
}

// OverwriteType is whose permissions an overwrite changes.
@[json_as_number]
pub enum OverwriteType {
	role   = 0
	member = 1
}

// ThreadAutoArchiveDuration is how long a thread stays in the channel list without messages, in
// minutes.
@[json_as_number]
pub enum ThreadAutoArchiveDuration {
	one_hour   = 60
	one_day    = 1440
	three_days = 4320
	one_week   = 10080
}

// VideoQualityMode is the camera quality of a voice channel: Discord's choice, or 720p.
@[json_as_number]
pub enum VideoQualityMode {
	auto = 1
	full = 2
}

// SortOrderType is how a forum sorts its posts.
@[json_as_number]
pub enum SortOrderType {
	latest_activity = 0
	creation_date   = 1
}

// ForumLayoutType is how a forum shows its posts.
@[json_as_number]
pub enum ForumLayoutType {
	not_set      = 0
	list_view    = 1
	gallery_view = 2
}

@[json_as_number]
pub enum MessageType {
	default                                      = 0
	recipient_add                                = 1
	recipient_remove                             = 2
	call                                         = 3
	channel_name_change                          = 4
	channel_icon_change                          = 5
	channel_pinned_message                       = 6
	user_join                                    = 7
	guild_boost                                  = 8
	guild_boost_tier_1                           = 9
	guild_boost_tier_2                           = 10
	guild_boost_tier_3                           = 11
	channel_follow_add                           = 12
	guild_discovery_disqualified                 = 14
	guild_discovery_requalified                  = 15
	guild_discovery_grace_period_initial_warning = 16
	guild_discovery_grace_period_final_warning   = 17
	thread_created                               = 18
	reply                                        = 19
	chat_input_command                           = 20
	thread_starter_message                       = 21
	guild_invite_reminder                        = 22
	context_menu_command                         = 23
	auto_moderation_action                       = 24
	role_subscription_purchase                   = 25
	interaction_premium_upsell                   = 26
	stage_start                                  = 27
	stage_end                                    = 28
	stage_speaker                                = 29
	stage_topic                                  = 31
	guild_application_premium_subscription       = 32
	guild_incident_alert_mode_enabled            = 36
	guild_incident_alert_mode_disabled           = 37
	guild_incident_report_raid                   = 38
	guild_incident_report_false_alarm            = 39
	purchase_notification                        = 44
	poll_result                                  = 46
}

// MessageReferenceType is why a message points to another: a reply, or a forward.
@[json_as_number]
pub enum MessageReferenceType {
	default = 0
	forward = 1
}

// MessageActivityType is what the Rich Presence button of a message does.
@[json_as_number]
pub enum MessageActivityType {
	join           = 1
	spectate       = 2
	listen         = 3
	join_request   = 5
	stream_request = 6
}

// ReactionType tells a normal reaction from a super reaction.
@[json_as_number]
pub enum ReactionType {
	normal = 0
	burst  = 1
}

// BaseThemeType is the mode of a theme shared in a message.
@[json_as_number]
pub enum BaseThemeType {
	unset    = 0
	dark     = 1
	light    = 2
	darker   = 3
	midnight = 4
}

@[json_as_number]
pub enum PollLayoutType {
	default = 1
}

@[json_as_number]
pub enum WebhookType {
	incoming         = 1
	channel_follower = 2
	application      = 3
}

@[json_as_number]
pub enum StickerType {
	standard = 1
	guild    = 2
}

@[json_as_number]
pub enum StickerFormatType {
	png    = 1
	apng   = 2
	lottie = 3
	gif    = 4
}

@[json_as_number]
pub enum VerificationLevel {
	none_     = 0
	low       = 1
	medium    = 2
	high      = 3
	very_high = 4
}

// DefaultNotificationLevel is which messages notify the members who did not choose.
@[json_as_number]
pub enum DefaultNotificationLevel {
	all_messages  = 0
	only_mentions = 1
}

// ExplicitContentFilterLevel is whose media Discord scans.
@[json_as_number]
pub enum ExplicitContentFilterLevel {
	disabled              = 0
	members_without_roles = 1
	all_members           = 2
}

// MfaLevel is whether moderating a server needs two-factor authentication.
@[json_as_number]
pub enum MfaLevel {
	none_    = 0
	elevated = 1
}

// PremiumTier is a server's boost level.
@[json_as_number]
pub enum PremiumTier {
	none_  = 0
	tier_1 = 1
	tier_2 = 2
	tier_3 = 3
}

@[json_as_number]
pub enum NsfwLevel {
	default        = 0
	explicit       = 1
	safe           = 2
	age_restricted = 3
}

@[json_as_number]
pub enum InteractionType {
	ping                             = 1
	application_command              = 2
	message_component                = 3
	application_command_autocomplete = 4
	modal_submit                     = 5
}

// InteractionCallbackType is how an interaction is answered.
@[json_as_number]
pub enum InteractionCallbackType {
	pong                                    = 1
	channel_message_with_source             = 4
	deferred_channel_message_with_source    = 5
	deferred_update_message                 = 6
	update_message                          = 7
	application_command_autocomplete_result = 8
	modal                                   = 9
	launch_activity                         = 12
}

// InteractionContextType is where a command can be used.
@[json_as_number]
pub enum InteractionContextType {
	guild           = 0
	bot_dm          = 1
	private_channel = 2
}

@[json_as_number]
pub enum ApplicationIntegrationType {
	guild_install = 0
	user_install  = 1
}

@[json_as_number]
pub enum ApplicationCommandType {
	chat_input          = 1
	user                = 2
	message             = 3
	primary_entry_point = 4
}

@[json_as_number]
pub enum ApplicationCommandOptionType {
	sub_command       = 1
	sub_command_group = 2
	string            = 3
	integer           = 4
	boolean           = 5
	user              = 6
	channel           = 7
	role              = 8
	mentionable       = 9
	number            = 10
	attachment        = 11
}

// EntryPointCommandHandlerType is who answers an entry point command: the app, or Discord by
// launching the Activity.
@[json_as_number]
pub enum EntryPointCommandHandlerType {
	app_handler             = 1
	discord_launch_activity = 2
}

@[json_as_number]
pub enum ApplicationCommandPermissionType {
	role    = 1
	user    = 2
	channel = 3
}

@[json_as_number]
pub enum EventWebhooksStatus {
	disabled            = 1
	enabled             = 2
	disabled_by_discord = 3
}

@[json_as_number]
pub enum EntitlementType {
	purchase                 = 1
	premium_subscription     = 2
	developer_gift           = 3
	test_mode_purchase       = 4
	free_purchase            = 5
	user_gift                = 6
	premium_purchase         = 7
	application_subscription = 8
}

@[json_as_number]
pub enum EntitlementOwnerType {
	guild = 1
	user  = 2
}

@[json_as_number]
pub enum SkuType {
	durable            = 2
	consumable         = 3
	subscription       = 5
	subscription_group = 6 // made by Discord for each subscription
}

@[json_as_number]
pub enum SubscriptionStatus {
	active   = 0
	inactive = 1
	ending   = 2 // active, but it will not renew
}

@[json_as_number]
pub enum InviteType {
	guild    = 0
	group_dm = 1
	friend   = 2
}

@[json_as_number]
pub enum InviteTargetType {
	stream               = 1
	embedded_application = 2
}

@[json_as_number]
pub enum InviteTargetUsersJobStatus {
	unspecified = 0
	processing  = 1
	completed   = 2
	failed      = 3
}

@[json_as_number]
pub enum StagePrivacyLevel {
	public     = 1 // deprecated by Discord
	guild_only = 2
}

@[json_as_number]
pub enum ScheduledEventPrivacyLevel {
	guild_only = 2
}

@[json_as_number]
pub enum ScheduledEventStatus {
	scheduled = 1
	active    = 2
	completed = 3
	canceled  = 4
}

@[json_as_number]
pub enum ScheduledEventEntityType {
	stage_instance = 1
	voice          = 2
	external       = 3
}

@[json_as_number]
pub enum AutoModerationEventType {
	message_send  = 1
	member_update = 2
}

@[json_as_number]
pub enum AutoModerationTriggerType {
	keyword        = 1
	spam           = 3
	keyword_preset = 4
	mention_spam   = 5
	member_profile = 6
}

@[json_as_number]
pub enum AutoModerationKeywordPreset {
	profanity      = 1
	sexual_content = 2
	slurs          = 3
}

@[json_as_number]
pub enum AutoModerationActionType {
	block_message            = 1
	send_alert_message       = 2
	timeout                  = 3
	block_member_interaction = 4
}

@[json_as_number]
pub enum OnboardingMode {
	default  = 0
	advanced = 1
}

@[json_as_number]
pub enum OnboardingPromptType {
	multiple_choice = 0
	dropdown        = 1
}

@[json_as_number]
pub enum IntegrationExpireBehavior {
	remove_role = 0
	kick        = 1
}

// StatusDisplayType is which text of an activity the member list shows.
@[json_as_number]
pub enum StatusDisplayType {
	name    = 0
	state   = 1
	details = 2
}

// VoiceEffectAnimationType is the animation of an emoji reaction in a voice channel.
@[json_as_number]
pub enum VoiceEffectAnimationType {
	premium = 0
	basic   = 1
}

// AuditLogEvent is what an audit log entry records.
@[json_as_number]
pub enum AuditLogEvent {
	guild_update                                = 1
	channel_create                              = 10
	channel_update                              = 11
	channel_delete                              = 12
	channel_overwrite_create                    = 13
	channel_overwrite_update                    = 14
	channel_overwrite_delete                    = 15
	channel_position_update                     = 16
	member_kick                                 = 20
	member_prune                                = 21
	member_ban_add                              = 22
	member_ban_remove                           = 23
	member_update                               = 24
	member_role_update                          = 25
	member_move                                 = 26
	member_disconnect                           = 27
	bot_add                                     = 28
	role_create                                 = 30
	role_update                                 = 31
	role_delete                                 = 32
	role_position_update                        = 33
	invite_create                               = 40
	invite_update                               = 41
	invite_delete                               = 42
	webhook_create                              = 50
	webhook_update                              = 51
	webhook_delete                              = 52
	emoji_create                                = 60
	emoji_update                                = 61
	emoji_delete                                = 62
	message_delete                              = 72
	message_bulk_delete                         = 73
	message_pin                                 = 74
	message_unpin                               = 75
	integration_create                          = 80
	integration_update                          = 81
	integration_delete                          = 82
	stage_instance_create                       = 83
	stage_instance_update                       = 84
	stage_instance_delete                       = 85
	sticker_create                              = 90
	sticker_update                              = 91
	sticker_delete                              = 92
	guild_scheduled_event_create                = 100
	guild_scheduled_event_update                = 101
	guild_scheduled_event_delete                = 102
	thread_create                               = 110
	thread_update                               = 111
	thread_delete                               = 112
	application_command_permission_update       = 121
	soundboard_sound_create                     = 130
	soundboard_sound_update                     = 131
	soundboard_sound_delete                     = 132
	auto_moderation_rule_create                 = 140
	auto_moderation_rule_update                 = 141
	auto_moderation_rule_delete                 = 142
	auto_moderation_block_message               = 143
	auto_moderation_flag_to_channel             = 144
	auto_moderation_user_communication_disabled = 145
	auto_moderation_quarantine_user             = 146
	creator_monetization_request_created        = 150
	creator_monetization_terms_accepted         = 151
	onboarding_prompt_create                    = 163
	onboarding_prompt_update                    = 164
	onboarding_prompt_delete                    = 165
	onboarding_create                           = 166
	onboarding_update                           = 167
	home_settings_create                        = 190
	home_settings_update                        = 191
	voice_channel_status_create                 = 192
	voice_channel_status_delete                 = 193
}

// GatewayOpcode is what a gateway payload is for.
@[json_as_number]
pub enum GatewayOpcode {
	dispatch                  = 0
	heartbeat                 = 1
	identify                  = 2
	presence_update           = 3
	voice_state_update        = 4
	resume                    = 6
	reconnect                 = 7
	request_guild_members     = 8
	invalid_session           = 9
	hello                     = 10
	heartbeat_ack             = 11
	request_soundboard_sounds = 31
	request_channel_info      = 43
}

// GatewayCloseCode is why Discord closed a gateway connection. WebSocket's own codes, such as
// 1000 and 1006, are not here, so `ShardDisconnect.code` is an int.
pub enum GatewayCloseCode {
	unknown_error         = 4000
	unknown_opcode        = 4001
	decode_error          = 4002
	not_authenticated     = 4003
	authentication_failed = 4004
	already_authenticated = 4005
	invalid_seq           = 4007
	rate_limited          = 4008
	session_timed_out     = 4009
	invalid_shard         = 4010
	sharding_required     = 4011
	invalid_api_version   = 4012
	invalid_intents       = 4013
	disallowed_intents    = 4014
}
