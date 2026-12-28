# Known V issues

veyfert works around these issues of V and its standard library. Each has an issue upstream, or a
note on why it has none yet; [PLAN.md](PLAN.md#7-risks-and-v-gaps-found) has the evidence and the
details.

V's master has fixed every reported issue below except #31772, #36118 and #36519, but V 0.5.3 does not
have the fixes, so the workarounds stay until a release does.

## The compiler

- V 0.5.3 mixes up a command, component, modal or event struct of your bot with a type of the same name
  in another module: one of veyfert, of V's library or of your own
  ([vlang/v#34962](https://github.com/vlang/v/issues/34962)). It compiles, but using it would end the
  bot, so veyfert ends the program when you register it, at startup, and says which struct to rename.
  Names such as `Ban`, `Role`, `User`, `Poll` or `Event` are affected, and `Config`, `Server`, `Status` or
  `Mode` because of V's library; call the struct `BanUser` or `PollCommand`. The command's name in
  Discord does not change. For an event of your own, `once`, `wait_for` and `collect` look when you call
  them. Some cases fail to compile instead: a struct shared by reference, as in `SharedKey[&Mode]`, and,
  with V's master too, a subcommand or a `collect` event named like a type of the module `veyfert`, such as
  `Cooldown` ([vlang/v#36118](https://github.com/vlang/v/issues/36118)).
- V's master since 2026-12-26 stops a build at 4096 generic instances, and on Linux and macOS a bot needs
  about 4500, nearly all of them of `json2`: `generic instantiation limit exceeded (4096)`
  ([vlang/v#36519](https://github.com/vlang/v/issues/36519)). About 1000 of them are of code that the bot
  does not use, which V compiles for its build cache: turn the cache off with `v -nocache run bot.v`, or
  with `VFLAGS=-nocache` for every command. If a large bot still goes over, build it with
  `-max-generic-instances 16384` too; that option breaks `v test`, and in `VFLAGS` also `v fmt` and
  `v version`. V 0.5.3 has neither the limit nor the option.
- With V 0.5.3, a bot that imports `marcrock22.veyfert` does not compile next to a folder named
  `veyfert`, such as a clone of this repository: V mixes both and says ``unknown attribute
  `veyfert.Declare` ``. Move one of them. It compiles with V's
  master of 2026-12-22.
- `v fmt` flattens field attributes that take several arguments
  ([vlang/v#32875](https://github.com/vlang/v/issues/32875)), so field attributes take one value
  each: `@[veyfert.Min: 1]`, never `@[Range(min: 1, max: 10)]`.
- A generic call under `$if a is Schema` is instantiated for every field
  ([vlang/v#32876](https://github.com/vlang/v/issues/32876)), so guards are found by their type;
  `v -check` misses a `$compile_error` in those branches
  ([vlang/v#32877](https://github.com/vlang/v/issues/32877)). That is also why
  `tests/check_docs.vsh` builds the examples instead of only checking them.
- In a generic function, `for x in list.map(...)` declares `x` as an `int` and the C compiler
  rejects it ([vlang/v#34972](https://github.com/vlang/v/issues/34972)): keep the list in a
  variable first.
- A call of a generic method that ends in `field: value` arguments, such as
  `ctx.modal(form, choices: {...})`, can fail in the C compiler with `'__map_lit_0' undeclared`
  ([vlang/v#35172](https://github.com/vlang/v/issues/35172)). veyfert calls your handlers in a way
  that avoids it. If you see it, write the struct out:
  `ctx.modal(form, veyfert.OpenModal{choices: {...}})`.
- A flag enum's built-in `zero()` is not found through a module prefix
  ([vlang/v#32882](https://github.com/vlang/v/issues/32882)), so `discord.no_permissions()`
  exists.
- Appending a struct that implements `IError` to an `[]IError` with `<<` stores a broken
  interface, and `msg()` on it panics ([vlang/v#32893](https://github.com/vlang/v/issues/32893)).
  veyfert casts first: `failures << IError(PluginError{...})`.
- In veyfert's builds, some generated C takes another expression's type or name: a generic method
  that only the library calls, and `time.now()` in `net.http.Server`'s `DebugHandler`. A minimal
  program does not show it, so it is not reported yet. veyfert avoids both: the library does not
  call its own event generics, and `veyfert.server` has its own small HTTP/1.1 server.
- A function type declares an enum backed by `u64` as C `int`
  ([vlang/v#32915](https://github.com/vlang/v/issues/32915)), so a `discord.Permissions` with
  permissions past bit 31, such as `moderate_members`, arrives as 0 through a callback or a
  closure. veyfert calls its permission hooks through a function type that takes `u64`; in your
  own callbacks, pass `u64(perms)` and convert it back.
- In a struct literal, a pointer is not turned into an optional interface field:
  `cache.Options{adapter: store}` fails, and `adapter: cache.Adapter(store)` works.

## json2

- `json2` writes `@[raw]` fields back as strings
  ([vlang/v#32879](https://github.com/vlang/v/issues/32879)), hence `discord.RawJson`.
- `json2.Null` in a sum type comes out as `{"_type":"Null"}`
  ([vlang/v#32880](https://github.com/vlang/v/issues/32880)), hence `discord.Nullable[T]`.
- Sum types are discriminated only by a `"_type"` key, so Discord's unions are flat structs or
  `discord.RawJson`.

## net.websocket

- It reports one close twice ([vlang/v#32878](https://github.com/vlang/v/issues/32878)), so a
  shard keeps the first report of each connection.
- It uses V's global `rand` generator, which is not thread safe, to mask frames, name clients and
  make handshake keys ([vlang/v#32886](https://github.com/vlang/v/issues/32886)). veyfert itself
  uses `crypto.rand`.
- `TcpConn.read` copies the connection while another thread writes to it
  ([vlang/v#32888](https://github.com/vlang/v/issues/32888)).
- `Client.close()` closes the socket while `listen()` reads from it, and clears the fragments
  of the message that `listen()` is reading
  ([vlang/v#32887](https://github.com/vlang/v/issues/32887)).
- Its server binds every interface, so `veyfert.testing` has its own on 127.0.0.1, and Windows
  does not ask about the firewall on every test run.
- Over `wss://`, it reads the TLS connection on one thread while others write to it, which neither
  TLS backend supports, as [vlang/v#31772](https://github.com/vlang/v/issues/31772) explains.
  The gateway sends heartbeats and payloads that way, and veyfert has no workaround yet: doing it
  safely needs non-blocking TLS with a lock, which belongs in `net.ssl`.

## Running with -race

`-race` does not exist on Windows; veyfert's CI runs it on Linux and macOS. `tests/tsan.supp`
suppresses only the races inside `net.websocket` listed above. Use it for veyfert or for your
bot:

```sh
TSAN_OPTIONS="suppressions=<path to veyfert>/tests/tsan.supp" v -race test .
```
