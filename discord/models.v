module discord

import json2

// Event names the gateway event that a payload type carries, for `Client.on`.
@[attribute]
pub struct Event {
pub:
	name string
}

// Payloads used by phase 0. Field names mirror Discord's JSON, which is snake_case like V;
// unknown fields are ignored. Generated models replace these in phase 2.

// AvatarDecoration is the frame around a user's avatar.
pub struct AvatarDecoration {
pub:
	asset  string
	sku_id ?Snowflake
}

// UserCollectibles is what a user shows off besides their avatar decoration.
pub struct UserCollectibles {
pub:
	nameplate ?Nameplate
}

// Nameplate is the background of a user's name in the member list.
pub struct Nameplate {
pub:
	sku_id  ?Snowflake
	asset   string
	label   string
	palette string // a color, such as crimson or bubble_gum
}

// PrimaryGuild is the server whose tag a user shows next to their name.
pub struct PrimaryGuild {
pub:
	identity_guild_id ?Snowflake
	identity_enabled  ?bool // none when Discord took the tag away
	tag               ?string
	badge             ?string // an image hash, for `guild_tag_badge_url`
}

// User is someone on Discord. The big objects that few users have are references, here and in the
// other models, so that the cache stays small; they read as any other optional field.
pub struct User {
pub:
	id                     Snowflake
	username               string
	discriminator          string
	global_name            ?string
	avatar                 ?string
	banner                 ?string
	accent_color           ?int
	bot                    bool
	system                 bool
	flags                  UserFlags
	public_flags           UserFlags
	mfa_enabled            bool // only the bot's own user
	verified               bool // only the bot's own user
	avatar_decoration_data ?AvatarDecoration
	collectibles           ?&UserCollectibles
	primary_guild          ?&PrimaryGuild
}

pub struct Member {
pub:
	user                         ?User
	nick                         ?string
	avatar                       ?string
	roles                        []Snowflake
	joined_at                    ?string
	premium_since                ?string
	deaf                         bool
	mute                         bool
	pending                      bool
	flags                        MemberFlags
	communication_disabled_until ?string
	banner                       ?string           // the member's banner in this guild
	avatar_decoration_data       ?AvatarDecoration // the one for this guild
	collectibles                 ?&UserCollectibles
	permissions                  ?string    // in interactions: the member's permissions in the channel
	guild_id                     ?Snowflake // set by member events and by the cache
}

// Application is the bot's application; READY carries only `id` and `flags`.
pub struct Application {
pub:
	id                             Snowflake
	name                           string
	icon                           ?string
	description                    string
	rpc_origins                    ?[]string
	bot_public                     bool
	bot_require_code_grant         bool
	bot                            ?User
	terms_of_service_url           ?string
	privacy_policy_url             ?string
	owner                          ?User
	verify_key                     string
	team                           ?RawJson
	guild_id                       ?Snowflake // such as a support server
	guild                          ?&Guild
	primary_sku_id                 ?Snowflake
	slug                           ?string
	cover_image                    ?string
	flags                          ?ApplicationFlags
	flags_new                      ?string // every flag, as a number too big for `flags`
	approximate_guild_count        ?int
	approximate_user_install_count ?int

	approximate_user_authorization_count ?int
	redirect_uris                        ?[]string
	interactions_endpoint_url            ?string
	role_connections_verification_url    ?string
	event_webhooks_url                   ?string
	event_webhooks_status                ?EventWebhooksStatus
	event_webhooks_types                 ?[]string
	tags                                 ?[]string
	install_params                       ?RawJson
	integration_types_config             ?RawJson
	custom_install_url                   ?string
}

pub struct UnavailableGuild {
pub:
	id Snowflake
}

@[Event('READY')]
pub struct Ready {
pub:
	v                  int // the API version
	user               User
	session_id         string
	resume_gateway_url string
	application        Application
	guilds             []UnavailableGuild
	shard              ?[]int // the shard's ID and how many there are
}

// GuildCreate is a guild the bot joins, or one that becomes available again; at startup the
// guilds arrive as RawGuildCreate.
@[Event('GUILD_CREATE')]
pub struct GuildCreate {
	Guild
}

pub struct InteractionOption {
pub:
	name    string
	kind    ApplicationCommandOptionType @[json: 'type']
	value   string                       @[raw] // the JSON text of a string, number or boolean
	options []InteractionOption
	focused bool
}

pub struct InteractionData {
pub:
	id             Snowflake // commands
	name           string
	kind           ApplicationCommandType @[json: 'type'] // commands
	options        []InteractionOption
	resolved       ?Resolved
	guild_id       ?Snowflake // the guild the command is registered to, when it is in only one
	target_id      ?Snowflake // the user or message a context menu command targets
	custom_id      ?string    // components and modals
	component_type ?ComponentType
	values         []string // what a select picked
	components     ?RawJson // what a modal sent
}

// IntegrationOwners is who installed the app, for the installations an interaction can use.
pub struct IntegrationOwners {
pub:
	guild ?Snowflake @[json: '0'] // the server; 0 in a DM with the bot
	user  ?Snowflake @[json: '1'] // who installed the app to their account
}

@[Event('INTERACTION_CREATE')]
pub struct Interaction {
pub:
	id              Snowflake
	application_id  Snowflake
	kind            InteractionType @[json: 'type']
	data            ?InteractionData
	guild           ?&Guild // partial: its ID and features
	guild_id        ?Snowflake
	channel         ?&Channel // partial
	channel_id      ?Snowflake
	member          ?Member
	user            ?User
	token           string
	locale          ?string
	guild_locale    ?string
	app_permissions ?string  // the bot's permissions in the channel
	message         ?Message // the message of a component
	context         ?InteractionContextType
	entitlements    []Entitlement // what the user or the server bought from the app
	version         int

	authorizing_integration_owners IntegrationOwners
	attachment_size_limit          int // in bytes
}

// Nullable writes JSON null when `is_null` is set. A `?Nullable[T]` field tells apart the
// three states a PATCH body needs: none omits the field, null clears it, a value sets it.
pub struct Nullable[T] {
pub:
	is_null bool
	value   T
}

pub fn (n Nullable[T]) to_json() string {
	if n.is_null {
		return 'null'
	}
	return json2.encode(n.value)
}

pub enum Status {
	online
	dnd
	idle
	invisible
}

@[json_as_number]
pub enum ActivityType {
	playing   = 0
	streaming = 1
	listening = 2
	watching  = 3
	custom    = 4
	competing = 5
}

pub struct Activity {
pub:
	name  string
	kind  ActivityType @[json: 'type']
	state ?string // the text of a custom status
	url   ?string // the stream of a streaming activity
}

pub struct Presence {
pub:
	status     Status = .online
	activities []Activity
	afk        bool
}

@[Event('RESUMED')]
pub struct Resumed {}

// MembersChunk is one part of the answer to a guild members request.
@[Event('GUILD_MEMBERS_CHUNK')]
pub struct MembersChunk {
pub:
	guild_id    Snowflake
	members     []Member
	chunk_index int
	chunk_count int
	not_found   []Snowflake // the requested IDs that are not members
	nonce       ?string
	presences   []MemberPresence
}

pub struct RateLimitedMeta {
pub:
	nonce ?string
}

// RateLimited is the gateway's answer to a request it limits, such as a members request.
@[Event('RATE_LIMITED')]
pub struct RateLimited {
pub:
	opcode      GatewayOpcode
	retry_after f64
	meta        RateLimitedMeta
}

// RawJson holds a JSON value as text. Generated models use it where Discord's spec has a
// union that V cannot model: it decodes any value and encodes the text as it is.
pub struct RawJson {
pub mut:
	text string
}

pub fn (r RawJson) to_json() string {
	return if r.text == '' { 'null' } else { r.text }
}

pub fn (mut r RawJson) from_json(value json2.Any) {
	r.text = json2.encode(value)
}

// decode reads the value as T, such as a generated endpoint's channel as a veyfert.Channel.
pub fn (r RawJson) decode[T]() !T {
	return json2.decode[T](r.text)!
}

// RoleColors is a role's color, or its gradient; three colors make the holographic style.
pub struct RoleColors {
pub:
	primary_color   int
	secondary_color ?int
	tertiary_color  ?int
}

// RoleTags says what a role belongs to, when members did not make it.
pub struct RoleTags {
pub mut:
	bot_id                  ?Snowflake
	integration_id          ?Snowflake
	subscription_listing_id ?Snowflake
	premium_subscriber      bool // the role of the members who boost the server
	available_for_purchase  bool
	guild_connections       bool // a linked role
}

// Discord writes the tags that are true as null, and leaves out the others.

pub fn (mut t RoleTags) from_json(value json2.Any) {
	tags := value.as_map()
	t.bot_id = tag_id(tags, 'bot_id')
	t.integration_id = tag_id(tags, 'integration_id')
	t.subscription_listing_id = tag_id(tags, 'subscription_listing_id')
	t.premium_subscriber = 'premium_subscriber' in tags
	t.available_for_purchase = 'available_for_purchase' in tags
	t.guild_connections = 'guild_connections' in tags
}

fn tag_id(tags map[string]json2.Any, name string) ?Snowflake {
	id := tags[name] or { return none }
	return Snowflake.parse(id.str()) or { return none }
}

pub fn (t RoleTags) to_json() string {
	mut tags := []string{}
	if id := t.bot_id {
		tags << '"bot_id":${id.to_json()}'
	}
	if id := t.integration_id {
		tags << '"integration_id":${id.to_json()}'
	}
	if id := t.subscription_listing_id {
		tags << '"subscription_listing_id":${id.to_json()}'
	}
	if t.premium_subscriber {
		tags << '"premium_subscriber":null'
	}
	if t.available_for_purchase {
		tags << '"available_for_purchase":null'
	}
	if t.guild_connections {
		tags << '"guild_connections":null'
	}
	return '{' + tags.join(',') + '}'
}

pub struct Role {
pub:
	id            Snowflake
	name          string
	color         int // the first of `colors`
	colors        RoleColors
	hoist         bool
	icon          ?string
	unicode_emoji ?string
	position      int
	permissions   string
	managed       bool
	mentionable   bool
	flags         RoleFlags
	tags          ?RoleTags
}

pub struct Attachment {
pub:
	id                  Snowflake
	filename            string
	title               ?string
	description         ?string // alt text
	size                int
	url                 string
	proxy_url           string
	content_type        ?string
	width               ?int
	height              ?int
	placeholder         ?string // a thumbhash of the image or video
	placeholder_version ?int
	ephemeral           bool
	duration_secs       ?f64    // audio and video
	waveform            ?string // of a voice message, in base64
	flags               AttachmentFlags
	// Only in clips of a stream:
	clip_participants []User
	clip_created_at   ?string
	application       ?&Application
}

// ForumTag is a tag that a forum offers for its posts.
pub struct ForumTag {
pub:
	id         Snowflake
	name       string
	moderated  bool // only members who manage threads can use it
	emoji_id   ?Snowflake
	emoji_name ?string
}

// DefaultReaction is the emoji of the reaction button of a forum's posts.
pub struct DefaultReaction {
pub:
	emoji_id   ?Snowflake
	emoji_name ?string
}

// Channel is any channel, thread included. Options and resolved data carry partial ones.
pub struct Channel {
pub:
	id                    Snowflake
	kind                  ChannelType @[json: 'type']
	guild_id              ?Snowflake
	position              ?int
	permission_overwrites []Overwrite
	name                  ?string
	topic                 ?string
	nsfw                  bool
	last_message_id       ?Snowflake
	bitrate               ?int
	user_limit            ?int
	rtc_region            ?string // none when Discord chooses the voice region
	video_quality_mode    ?VideoQualityMode
	rate_limit_per_user   ?int
	parent_id             ?Snowflake
	owner_id              ?Snowflake // threads
	thread_metadata       ?ThreadMetadata
	member                ?&ThreadMember // the bot's, in the threads it joined
	message_count         ?int
	total_message_sent    ?int // like `message_count`, but deleted messages count too
	member_count          ?int
	last_pin_timestamp    ?string
	status                ?string // a voice channel's status line
	permissions           ?string // in interactions: the permissions there of the user who ran it
	app_permissions       ?string // in interactions: the bot's permissions there
	flags                 ChannelFlags

	default_auto_archive_duration      ?ThreadAutoArchiveDuration // of new threads
	default_thread_rate_limit_per_user ?int
	// Forums:
	available_tags         []ForumTag
	applied_tags           []Snowflake // of a post
	default_reaction_emoji ?DefaultReaction
	default_sort_order     ?SortOrderType // none when it was not chosen
	default_forum_layout   ?ForumLayoutType
	// Direct messages:
	recipients     []User
	icon           ?string
	application_id ?Snowflake // the app that made the group
	managed        bool
}

// Overwrite changes the permissions of a role or a member in a channel.
pub struct Overwrite {
pub:
	id    Snowflake
	kind  OverwriteType @[json: 'type']
	allow string
	deny  string
}

pub struct ThreadMetadata {
pub:
	archived              bool
	auto_archive_duration ThreadAutoArchiveDuration
	archive_timestamp     string
	locked                bool
	invitable             ?bool
	create_timestamp      ?string // none in threads made before 2022
}

// Mentionable is a user or a role picked in a mentionable option.
pub struct Mentionable {
pub:
	id     Snowflake
	user   ?User
	member ?Member
	role   ?Role
}

// Nonce is what a message was sent with to recognize it later: a text, or a number as text.
pub struct Nonce {
pub mut:
	text string
}

pub fn (n Nonce) str() string {
	return n.text
}

pub fn (mut n Nonce) from_json_string(raw string) ! {
	n.text = raw
}

pub fn (mut n Nonce) from_json_number(raw string) ! {
	n.text = raw
}

pub fn (n Nonce) to_json() string {
	return json2.encode(n.text)
}

// MentionedUser is a user a message mentions. Messages from the gateway bring their member too.
pub struct MentionedUser {
	User
pub:
	member ?&Member // partial: without `user`
}

// ChannelMention is a channel that a message from another server mentions.
pub struct ChannelMention {
pub:
	id       Snowflake
	guild_id Snowflake
	kind     ChannelType @[json: 'type']
	name     string
}

// MessageReaction is an emoji under a message, with how many used it.
pub struct MessageReaction {
pub:
	count         int // super reactions included
	count_details ReactionCounts
	me            bool // the bot used it
	me_burst      bool
	emoji         Emoji
	burst_colors  []string
}

pub struct ReactionCounts {
pub:
	burst  int
	normal int
}

// MessageSnapshot is a message as it was when someone forwarded it. It only has the content,
// embeds, attachments, components, stickers, mentions, flags, kind and timestamps.
pub struct MessageSnapshot {
pub:
	message Message
}

// InteractionMetadata is the interaction that a message answers.
pub struct InteractionMetadata {
pub:
	id   Snowflake
	kind InteractionType @[json: 'type']
	user User

	authorizing_integration_owners  IntegrationOwners
	original_response_message_id    ?Snowflake            // in follow-ups
	target_user                     ?User                 // of a user command
	target_message_id               ?Snowflake            // of a message command
	interacted_message_id           ?Snowflake            // the message of the component
	triggering_interaction_metadata ?&InteractionMetadata // what opened the modal
}

// StickerItem is a sticker in a message; `c.guilds.stickers` fetches the rest of a guild's.
pub struct StickerItem {
pub:
	id          Snowflake
	name        string
	format_type StickerFormatType
}

// MessageCall is the call of a private message.
pub struct MessageCall {
pub:
	participants    []Snowflake
	ended_timestamp ?string
}

// MessageActivity is an invitation to a game, from Rich Presence.
pub struct MessageActivity {
pub:
	kind     MessageActivityType @[json: 'type']
	party_id ?string
}

// RoleSubscriptionData is the subscription that a message announces.
pub struct RoleSubscriptionData {
pub:
	role_subscription_listing_id Snowflake
	tier_name                    string
	total_months_subscribed      int
	is_renewal                   bool
}

// SharedClientTheme is a theme of the Discord client that a message shares.
pub struct SharedClientTheme {
pub:
	colors         []string // up to 5, in hexadecimal
	gradient_angle int      // up to 360
	base_mix       int      // up to 100
	base_theme     ?BaseThemeType
}

pub struct Message {
pub:
	id                Snowflake
	channel_id        Snowflake
	channel_type      ?ChannelType // in messages from the gateway
	guild_id          ?Snowflake
	author            User
	member            ?Member // the author's member, in guild messages from the gateway
	content           string  // needs the MESSAGE_CONTENT intent, except in DMs and mentions
	timestamp         string
	edited_timestamp  ?string
	tts               bool
	mention_everyone  bool
	mentions          []MentionedUser
	mention_roles     []Snowflake
	mention_channels  []ChannelMention // only in messages that came from another server
	attachments       []Attachment
	embeds            []Embed
	sticker_items     []StickerItem
	reactions         []MessageReaction // in fetched messages
	pinned            bool
	webhook_id        ?Snowflake
	kind              MessageType @[json: 'type']
	flags             MessageFlags
	nonce             ?Nonce
	position          ?int       // about where it is in its thread
	application_id    ?Snowflake // the app that answered an interaction or owns the webhook
	message_reference ?MessageReference
	// The message this one replies to, or the one a thread started from. None in other messages,
	// and when it was deleted or Discord did not look for it.
	referenced_message     ?&Message
	message_snapshots      []MessageSnapshot // the forwarded messages
	interaction_metadata   ?&InteractionMetadata
	thread                 ?&Channel  // the thread that started from this message
	components             ?RawJson   // as Discord sent them; build new ones with the constructors
	resolved               ?&Resolved // what the default values of its selects point to
	poll                   ?&Poll
	call                   ?&MessageCall
	activity               ?&MessageActivity
	application            ?&Application // of `activity`
	role_subscription_data ?&RoleSubscriptionData
	shared_client_theme    ?&SharedClientTheme
	actor                  ?&User // who caused a system message, when it is not the author: who added the bot
}

pub struct MessageReference {
pub:
	kind               ?MessageReferenceType @[json: 'type'] // none is a reply
	message_id         ?Snowflake
	channel_id         ?Snowflake
	guild_id           ?Snowflake
	fail_if_not_exists ?bool
}

// Resolved holds the users, roles, channels, attachments and messages that options and
// context menus point to, by ID.
pub struct Resolved {
pub:
	users       map[string]User
	members     map[string]Member
	roles       map[string]Role
	channels    map[string]Channel
	attachments map[string]Attachment
	messages    map[string]Message
}

pub struct Webhook {
pub:
	id             Snowflake
	kind           WebhookType @[json: 'type']
	guild_id       ?Snowflake
	channel_id     ?Snowflake
	name           ?string
	avatar         ?string
	token          ?string // set for the incoming webhooks the bot can read
	application_id ?Snowflake
	user           ?User // who made it
	url            ?string
	// Of a webhook that copies an announcement channel's posts; both partial.
	source_guild   ?Guild
	source_channel ?Channel
}

pub struct Ban {
pub:
	reason ?string
	user   User
}
