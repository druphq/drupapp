# Network

## Overview

Everything that talks to drup-api: one shared dio client with its interceptors (auth, errors, retry, token refresh), and one shared Socket.IO client for live rides. Screens and notifiers never build their own HTTP or socket clients; they go through repositories that use these.

## Key files

| File | Owns |
|---|---|
| `dio_client.dart` | `DioClient.instance` singleton, base URL from `.env`, interceptor order, `onSessionEnded` |
| `interceptors/error_interceptor.dart` | the one place a `DioException` becomes a plain words `ApiException` |
| `interceptors/refresh_token_interceptor.dart` | 401 handling: one shared refresh at a time, then the request is sent again |
| `interceptors/auth_interceptor.dart` | adds `Authorization: Bearer <access token>` |
| `api_exceptions.dart` | `ApiException` types and `plainErrorMessage` / `plainServerMessage` for screens |
| `api.dart`, `api_response.dart` | route constants (`ApiRoutes`) and the `{ success, message, data }` envelope |
| `socket_client.dart` | the socket singleton, connect with the current token, rejoin rooms after reconnect |
| `socket_events.dart`, `socket_models.dart`, `socket_session.dart` | event names, payload models, and wiring events into notifiers |

## Conventions

- Interceptor order matters and is set once in `_setupInterceptors`: error, auth, logger (debug only), retry, refresh. The cache and connectivity interceptors are written but switched off.
- Translate errors only in `ErrorInterceptor`; add new wording there or in `plainServerMessage`, never in a screen.
- While one refresh runs, every other 401 waits on the same `Completer` instead of starting its own. Sign in, code and refresh routes are never refreshed. Tokens are cleared only when the refresh itself is refused, which calls `DioClient.onSessionEnded`.
- A request sent again after a refresh returns its own result, even another error; that never counts as a failed refresh.
- New socket event names go in `socket_events.dart` with a model in `socket_models.dart`. Rooms the app joined (`ride:join`) are joined again after every reconnect, because the server forgets them, and the token is read again before each reconnect.

## Gotchas

- `DioClient.baseUrl` force unwraps `API_BASE_URL`; a missing `.env` key crashes on first request.
- `ApiService` (`lib/data/api/api_service.dart`) returns a failed response instead of throwing, while repositories using dio directly get exceptions; check which one a caller uses before handling errors.

## Related specs

- [0008 sign in code fills itself from the SMS](../../docs/specs/0008-sms-code-autofill/index.md) (auth routes)
- [0009 in app audio calls](../../docs/specs/0009-in-app-audio-calls/index.md) (new call events and the `person:<userId>` room)

_Drafted by /audit from the repo, worth a quick human pass. Edit freely: once a line stops matching this draft, later runs treat it as curated and will flag rather than overwrite it._
