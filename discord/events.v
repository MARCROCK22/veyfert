module discord

import json2

// Gateway structures and events. Field names mirror Discord's JSON; unknown fields are ignored.
//
// `old` is not Discord's: it is what the cache had before the event changed or deleted it, and
// none when the cache did not have it. Messages are only cached with `cache.Options.messages`.

pub struct Guild {
pub:
	id                         Snowflake
	name                       string
	icon                       ?string
	splash                     ?string
	discovery_splash           ?string
	banner                     ?string
	description                ?string
	owner                      bool    // in the bot's list of guilds: whether the bot owns it
	permissions                ?string // in the bot's list of guilds: the bot's
	owner_id                   Snowflake
	application_id             ?Snowflake // the bot that made the guild
	afk_channel_id             ?Snowflake
	afk_timeout                int
	widget_enabled             bool
	widget_channel_id          ?Snowflake
	verification_level         VerificationLevel
	explicit_content_filter    ExplicitContentFilterLevel
	mfa_level                  MfaLevel
	features                   []string
	premium_tier               PremiumTier
	premium_subscription_count ?int
	preferred_locale           string
	system_channel_id          ?Snowflake
	system_channel_flags       SystemChannelFlags
	rules_channel_id           ?Snowflake
	public_updates_channel_id  ?Snowflake
	safety_alerts_channel_id   ?Snowflake
	vanity_url_code            ?string
	nsfw_level                 NsfwLevel
	unavailable                bool
	max_presences              ?int
	max_members                ?int
	max_video_channel_users    ?int
	approximate_member_count   ?int // in guilds fetched with counts
	approximate_presence_count ?int
	welcome_screen             ?&WelcomeScreen // in the guild of an invite
	incidents_data             ?&IncidentActions

	default_message_notifications DefaultNotificationLevel
	max_stage_video_channel_users ?int
	premium_progress_bar_enabled  bool
	// Only in GUILD_CREATE. The cache keeps them apart, so cached guilds have them empty.
	joined_at       ?string
	large           bool
	member_count    int
	roles           []Role
	emojis          []GuildEmoji
	stickers        []Sticker
	channels        []Channel
	threads         []Channel
	members         []Member
	presences       []MemberPresence
	voice_states    []VoiceState
	stage_instances []StageInstance

	guild_scheduled_events []ScheduledEvent
	soundboard_sounds      []SoundboardSound
}

pub struct GuildEmoji {
pub:
	id             ?Snowflake
	name           ?string
	roles          []Snowflake
	user           ?User
	require_colons bool
	managed        bool
	animated       bool
	available      bool
}

pub struct Sticker {
pub:
	id          Snowflake
	name        string
	description ?string
	tags        string
	kind        StickerType @[json: 'type']
	format_type StickerFormatType
	available   bool
	guild_id    ?Snowflake
	user        ?User // who uploaded a guild's sticker
	// Discord's own stickers:
	pack_id    ?Snowflake
	sort_value ?int // its place in the pack
}

// MemberPresence is a member's status and activities.
pub struct MemberPresence {
pub:
	user          User // only `id` is sure to be set
	guild_id      ?Snowflake
	status        string // online, idle, dnd or offline
	activities    []PresenceActivity
	client_status ClientStatus
}

// PresenceUpdate needs the GUILD_PRESENCES intent.
@[Event('PRESENCE_UPDATE')]
pub struct PresenceUpdate {
	MemberPresence
pub:
	old ?MemberPresence
}

// PresenceActivity is what a user is doing: a game, a song, a custom status…
pub struct PresenceActivity {
pub:
	name                string
	kind                ActivityType @[json: 'type']
	url                 ?string
	created_at          i64 // in milliseconds since the Unix epoch
	timestamps          ?ActivityTimestamps
	application_id      ?Snowflake
	status_display_type ?StatusDisplayType
	details             ?string
	details_url         ?string
	state               ?string
	state_url           ?string
	emoji               ?Emoji
	party               ?&ActivityParty
	assets              ?&ActivityAssets
	secrets             ?&ActivitySecrets
	instance            bool
	flags               ActivityFlags
	buttons             []string // their labels; bots cannot read the links
}

// ActivityTimestamps is when an activity started and when it ends, in milliseconds since the
// Unix epoch.
pub struct ActivityTimestamps {
pub mut:
	start ?i64
	end   ?i64
}

// The game writes these numbers, so one with decimals or too big is read as well as it can be: a
// failure would lose the whole event, and a GUILD_CREATE carries the presence of every member.
pub fn (mut t ActivityTimestamps) from_json(value json2.Any) {
	times := value.as_map()
	if start := times['start'] {
		t.start = start.i64()
	}
	if end := times['end'] {
		t.end = end.i64()
	}
}

pub struct ActivityParty {
pub:
	id   ?string
	size []int // how many are in it, and how many fit
}

// ActivityAssets are the images of an activity: hashes for `app_asset_url`, or `mp:` links.
pub struct ActivityAssets {
pub:
	large_image        ?string
	large_text         ?string
	large_url          ?string
	small_image        ?string
	small_text         ?string
	small_url          ?string
	invite_cover_image ?string
}

pub struct ActivitySecrets {
pub:
	join     ?string
	spectate ?string
	match_   ?string @[json: 'match']
}

// ClientStatus is the status on each kind of device; none is offline.
pub struct ClientStatus {
pub:
	desktop ?string
	mobile  ?string
	web     ?string
	vr      ?string
}

// VoiceState is who is in which voice channel; a none `channel_id` means the user left. Listen
// to VoiceStateUpdate to get the previous state as well.
@[Event('VOICE_STATE_UPDATE')]
pub struct VoiceState {
pub:
	guild_id    ?Snowflake
	channel_id  ?Snowflake
	user_id     Snowflake
	member      ?Member
	session_id  string
	deaf        bool
	mute        bool
	self_deaf   bool
	self_mute   bool
	self_stream ?bool
	self_video  bool
	suppress    bool

	request_to_speak_timestamp ?string // when they raised their hand in a stage
}

// VoiceStateUpdate is a user joining, moving, leaving or muting. `old` has the channel they were
// in.
@[Event('VOICE_STATE_UPDATE')]
pub struct VoiceStateUpdate {
	VoiceState
pub:
	old ?VoiceState
}

pub struct StageInstance {
pub:
	id            Snowflake
	guild_id      Snowflake
	channel_id    Snowflake
	topic         string
	privacy_level StagePrivacyLevel

	guild_scheduled_event_id ?Snowflake
}

@[Event('GUILD_UPDATE')]
pub struct GuildUpdate {
	Guild
pub:
	old ?Guild
}

// GuildDelete is a guild the bot left or was removed from, or, with `unavailable`, an outage.
@[Event('GUILD_DELETE')]
pub struct GuildDelete {
pub:
	id          Snowflake
	unavailable bool
	old         ?Guild
}

@[Event('CHANNEL_CREATE')]
pub struct ChannelCreate {
	Channel
}

@[Event('CHANNEL_UPDATE')]
pub struct ChannelUpdate {
	Channel
pub:
	old ?Channel
}

@[Event('CHANNEL_DELETE')]
pub struct ChannelDelete {
	Channel
}

@[Event('THREAD_CREATE')]
pub struct ThreadCreate {
	Channel
pub:
	newly_created bool // false when the bot was added to a thread that existed
}

@[Event('THREAD_UPDATE')]
pub struct ThreadUpdate {
	Channel
pub:
	old ?Channel
}

@[Event('THREAD_DELETE')]
pub struct ThreadDelete {
	Channel // Discord sends only its ID, kind, guild and parent
pub:
	old ?Channel
}

@[Event('THREAD_LIST_SYNC')]
pub struct ThreadListSync {
pub:
	guild_id    Snowflake
	channel_ids []Snowflake
	threads     []Channel
	members     []ThreadMember // the bot's, in the threads it joined
}

@[Event('GUILD_ROLE_CREATE')]
pub struct GuildRoleCreate {
pub:
	guild_id Snowflake
	role     Role
}

@[Event('GUILD_ROLE_UPDATE')]
pub struct GuildRoleUpdate {
pub:
	guild_id Snowflake
	role     Role
	old      ?Role
}

@[Event('GUILD_ROLE_DELETE')]
pub struct GuildRoleDelete {
pub:
	guild_id Snowflake
	role_id  Snowflake
	old      ?Role
}

// GuildMemberAdd, GuildMemberUpdate and GuildMemberRemove need the GUILD_MEMBERS intent.
@[Event('GUILD_MEMBER_ADD')]
pub struct GuildMemberAdd {
	Member
}

@[Event('GUILD_MEMBER_UPDATE')]
pub struct GuildMemberUpdate {
	Member
pub:
	old ?Member
}

@[Event('GUILD_MEMBER_REMOVE')]
pub struct GuildMemberRemove {
pub:
	guild_id Snowflake
	user     User
	old      ?Member
}

@[Event('GUILD_EMOJIS_UPDATE')]
pub struct GuildEmojisUpdate {
pub:
	guild_id Snowflake
	emojis   []GuildEmoji
	old      ?[]GuildEmoji
}

@[Event('GUILD_STICKERS_UPDATE')]
pub struct GuildStickersUpdate {
pub:
	guild_id Snowflake
	stickers []Sticker
	old      ?[]Sticker
}

@[Event('GUILD_BAN_ADD')]
pub struct GuildBanAdd {
pub:
	guild_id Snowflake
	user     User
}

@[Event('GUILD_BAN_REMOVE')]
pub struct GuildBanRemove {
pub:
	guild_id Snowflake
	user     User
}

@[Event('MESSAGE_CREATE')]
pub struct MessageCreate {
	Message
}

@[Event('MESSAGE_UPDATE')]
pub struct MessageUpdate {
	Message
pub:
	old ?Message
}

@[Event('MESSAGE_DELETE')]
pub struct MessageDelete {
pub:
	id         Snowflake
	channel_id Snowflake
	guild_id   ?Snowflake
	old        ?Message
}

@[Event('MESSAGE_DELETE_BULK')]
pub struct MessageDeleteBulk {
pub:
	ids        []Snowflake
	channel_id Snowflake
	guild_id   ?Snowflake
	old        []Message // the ones the cache had, in the order of `ids`
}

@[Event('MESSAGE_REACTION_ADD')]
pub struct MessageReactionAdd {
pub:
	user_id    Snowflake
	channel_id Snowflake
	message_id Snowflake
	guild_id   ?Snowflake
	member     ?Member
	emoji      Emoji
	burst      bool
	kind       ReactionType @[json: 'type']

	burst_colors      []string
	message_author_id ?Snowflake
}

@[Event('MESSAGE_REACTION_REMOVE')]
pub struct MessageReactionRemove {
pub:
	user_id    Snowflake
	channel_id Snowflake
	message_id Snowflake
	guild_id   ?Snowflake
	emoji      Emoji
	burst      bool
	kind       ReactionType @[json: 'type']
}

@[Event('TYPING_START')]
pub struct TypingStart {
pub:
	channel_id Snowflake
	guild_id   ?Snowflake
	user_id    Snowflake
	timestamp  i64
	member     ?Member
}

@[Event('USER_UPDATE')]
pub struct UserUpdate {
	User
pub:
	old ?User
}

@[Event('STAGE_INSTANCE_CREATE')]
pub struct StageInstanceCreate {
	StageInstance
}

@[Event('STAGE_INSTANCE_UPDATE')]
pub struct StageInstanceUpdate {
	StageInstance
pub:
	old ?StageInstance
}

@[Event('STAGE_INSTANCE_DELETE')]
pub struct StageInstanceDelete {
	StageInstance
}
