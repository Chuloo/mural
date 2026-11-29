# Google AI Studio provider

Mural can use a personal Google AI Studio API key directly from the iPhone or Android app. Select **Google AI Studio** in **Settings → Advanced → Personal key provider**, then set **Conversation access** to **My API key** and save a key created at [Google AI Studio](https://aistudio.google.com/app/apikey). The key is stored in the platform’s protected credential store and is never included in learning backups or source files.

The provider uses separate models for conversation, subtitle translation and text helpers because Google exposes them through different model contracts:

- `gemini-3.8-live` handles the Live API conversation over a direct WebSocket, with 16 kHz PCM input, 24 kHz PCM output and input/output transcription. It also proposes vocabulary during the conversation, so Live-session flashcards do not make another Gemma request. Mural saves a proposal only when it matches the learner's transcript.
- `gemini-3.5-live-translate-preview` translates the Gemini Live speaker audio for meaning subtitles in Google AI Studio personal-key conversations. Mural resamples the generated 24 kHz audio to the model's 16 kHz input, displays its output transcription, and discards its generated audio. This model accepts audio, not subtitle text.
- `gemma-4-31b-it` handles the remaining text requests, including assessments, word lookups and optional grounded search. It is not used to translate subtitles in Google AI Studio Live conversations.

Google documents the audio-only input and subtitle transcription setup in its [Live Translate guide](https://ai.google.dev/gemini-api/docs/live-api/live-translate). Gemma’s support for the remaining text tasks is covered by its [Gemma API guide](https://ai.google.dev/gemma/docs/core/gemma_on_gemini_api); see the [Live API WebSocket guide](https://ai.google.dev/gemini-api/docs/live-api/get-started-websocket) for conversation audio.

OpenAI remains the default personal-key provider and its WebRTC/server-session path is unchanged. Google AI Studio is a direct client path, so the personal-key flow needs no Mural API or database migration; Live voice still requires the platform microphone permission. Hosted-account conversations continue to use OpenAI regardless of the personal-key selection. Japanese and Korean are admitted by the hosted server source in this change, but production deployment is still required before they work with Mural minutes. This PR does not deploy production.

Google AI Studio keys are personal billing credentials. Use a restricted key where possible, keep it out of logs and screenshots, and rotate it in AI Studio if the device is lost. Google recommends ephemeral tokens for production client applications; this repository’s personal-build flow follows the requested API-key model instead.
