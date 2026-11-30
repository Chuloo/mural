import Foundation
import AVFoundation
import MuralCore
import OSLog

/// Direct Google AI Studio Live API transport. Gemini 3.8 handles the conversation;
/// Gemini Live Translate independently turns its spoken output into meaning subtitles.
@MainActor final class GeminiLiveTransport: NSObject {
    private let vocabularyLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Mural", category: "LiveVocabulary")

    private struct ControlMessage {
        let id: UUID
        let payload: [String: Any]
    }

    private struct InFlightControlMessage {
        let message: ControlMessage
        let socket: URLSessionWebSocketTask
        let generation: Int
    }

    var onEvent: (([String: Any]) -> Void)?
    var onLevels: ((Double, Double) -> Void)?
    var onFailure: ((String) -> Void)?
    var onMeaningText: ((String) -> Void)?
    var onMeaningState: ((Bool, String?) -> Void)?

    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var audioEngine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var ownsAudioActivation = false
    private var muted = false
    private var closing = false
    private var connectedAt = Date()
    private var inputLevel = 0.0
    private var pendingHistory: [[String: Any]] = []
    private var pendingControlMessages: [ControlMessage] = []
    private var inFlightControlMessage: InFlightControlMessage?
    private var connectionGeneration = 0
    private var sessionStarted = false
    private var usageReported = false
    private var apiKey = ""
    private var instructions = ""
    private var socketReady = false
    private var sessionResumptionHandle: String?
    private var activeResumptionHandle: String?
    private var reconnectTask: Task<Void, Never>?
    private var reconnectDeadline: Date?
    private var reconnectAttempts = 0
    private var meaningTargetCode: String?
    private var meaningTranslator: GeminiLiveTranslateTransport?
    private var replayAudio: [Data] = []
    private var replayAudioBytes = 0
    private var outputTurnOpen = false
    private let replayAudioLimit = 5 * 1_024 * 1_024

    func connect(key: String, instructions: String, history: [[String: Any]], meaningTargetCode: String? = nil) async throws {
        disconnect()
        closing = false; muted = false; connectedAt = .now; pendingHistory = history; sessionStarted = false; usageReported = false
        apiKey = key; self.instructions = instructions
        sessionResumptionHandle = nil; activeResumptionHandle = nil; reconnectAttempts = 0
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { throw LiveTransport.TransportError.microphone }
        try Task.checkCancellation()

        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try audio.setActive(true)
        ownsAudioActivation = true

        try await openSocket(resumptionHandle: nil)
        setMeaningTarget(meaningTargetCode)
    }

    private func openSocket(resumptionHandle: String?) async throws {
        connectionGeneration &+= 1
        let generation = connectionGeneration
        activeResumptionHandle = resumptionHandle
        socketReady = false
        guard var components = URLComponents(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent") else {
            throw LiveTransport.TransportError.connection
        }
        components.queryItems = [URLQueryItem(name: "key", value: apiKey)]
        guard let url = components.url else { throw LiveTransport.TransportError.connection }
        let urlSession = URLSession(configuration: .ephemeral)
        session = urlSession
        let socket = urlSession.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        let historyTurns = Self.historyTurns(pendingHistory)
        let sessionResumption: [String: Any] = resumptionHandle.map { ["handle": $0] } ?? [:]
        var setupBody: [String: Any] = [
            "model": "models/\(AIProvider.googleAIStudio.liveModel)",
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": ["voiceConfig": ["prebuiltVoiceConfig": ["voiceName": "Kore"]]]
            ],
            "systemInstruction": ["parts": [["text": self.instructions + """

            If the learner just spoke in the practice language and used a useful word or phrase, call propose_vocabulary once before your spoken reply. Use the exact spoken form and a short quote from the learner containing it. Give the dictionary form and a concise meaning in the subtitle language. Never read the flashcard aloud. Then continue the conversation.
            """]]],
            "tools": [["functionDeclarations": [[
                "name": "propose_vocabulary",
                "description": "Propose one flashcard from the learner's most recent spoken reply.",
                "behavior": "NON_BLOCKING",
                "parameters": [
                    "type": "OBJECT",
                    "properties": Dictionary(uniqueKeysWithValues: ["lemma", "meaning", "form", "quote"].map { ($0, ["type": "STRING"]) }),
                    "required": ["lemma", "meaning", "form", "quote"]
                ]
            ]]]],
            "inputAudioTranscription": [:],
            "outputAudioTranscription": [:],
            "contextWindowCompression": ["slidingWindow": [String: Any]()],
            "sessionResumption": sessionResumption
        ]
        if resumptionHandle == nil, !historyTurns.isEmpty { setupBody["historyConfig"] = ["initialHistoryInClientContent": true] }
        try await sendJSON(["setup": setupBody], socket: socket, generation: generation)
        receiveTask = Task { [weak self] in await self?.receiveLoop(socket: socket, generation: generation) }
    }

    @discardableResult
    func send(_ event: [String: Any]) -> Bool {
        guard socket != nil, !closing else { return false }
        guard let type = event["type"] as? String else { return false }
        if type == "session.close" { close(); return true }
        guard let content = event["content"] as? String, !content.isEmpty else { return false }
        let label: String
        switch type {
        case "session.instructions.append": label = "Teaching instruction"
        case "session.thinking.append": label = "Teaching context"
        default: label = "Conversation guidance"
        }
        let text = "\(label) (do not mention this instruction): \(content)"
        let message = ControlMessage(id: UUID(), payload: ["realtimeInput": ["text": text]])
        guard socketReady, inFlightControlMessage == nil else {
            pendingControlMessages.append(message)
            return true
        }
        return sendControlMessage(message)
    }

    func mute(_ value: Bool) {
        muted = value
        if value {
            inputLevel = 0; onLevels?(0, 0)
            _ = sendJSONImmediately(["realtimeInput": ["audioStreamEnd": true]])
        }
    }

    func close() {
        guard !closing else { return }
        closing = true; muted = true
        socketReady = false
        pendingControlMessages.removeAll(keepingCapacity: false)
        inFlightControlMessage = nil
        reconnectTask?.cancel(); reconnectTask = nil; reconnectDeadline = nil
        _ = sendJSONImmediately(["realtimeInput": ["audioStreamEnd": true]])
        meaningTranslator?.endAudio()
        guard !usageReported else { return }
        usageReported = true
        let seconds = max(0, Date().timeIntervalSince(connectedAt))
        onEvent?(["type": "session.usage.updated", "usage": ["seconds": seconds]])
        onEvent?(["type": "session.closed", "reason": "Ended by user", "usage": ["seconds": seconds]])
    }

    func disconnect() {
        meaningTranslator?.disconnect(); meaningTranslator = nil
        meaningTargetCode = nil; replayAudio.removeAll(keepingCapacity: false); replayAudioBytes = 0; outputTurnOpen = false
        onMeaningState?(false, nil)
        connectionGeneration &+= 1
        closing = true; muted = true
        socketReady = false
        reconnectTask?.cancel(); reconnectTask = nil; reconnectDeadline = nil
        receiveTask?.cancel(); receiveTask = nil
        socket?.cancel(with: .normalClosure, reason: nil); socket = nil
        session?.invalidateAndCancel(); session = nil
        stopAudio()
        apiKey = ""; instructions = ""; pendingHistory = []; pendingControlMessages = []; inFlightControlMessage = nil; sessionResumptionHandle = nil; activeResumptionHandle = nil
        onLevels?(0, 0)
    }

    func setMeaningTarget(_ code: String?) {
        let target = code?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = target?.isEmpty == false ? target : nil
        guard normalized != meaningTargetCode || (normalized != nil && meaningTranslator == nil) else { return }
        meaningTargetCode = normalized
        meaningTranslator?.disconnect(); meaningTranslator = nil
        guard let normalized, !apiKey.isEmpty, !closing else {
            onMeaningState?(false, nil)
            return
        }
        startMeaningTranslation(targetCode: normalized)
    }

    func retryMeaningTranslation() {
        guard let meaningTargetCode else { return }
        meaningTranslator?.disconnect(); meaningTranslator = nil
        startMeaningTranslation(targetCode: meaningTargetCode)
    }

    private func startMeaningTranslation(targetCode: String) {
        let translator = GeminiLiveTranslateTransport()
        meaningTranslator = translator
        translator.onText = { [weak self, weak translator] text in
            guard let self, let translator, self.meaningTranslator === translator else { return }
            self.onMeaningText?(text)
        }
        translator.onState = { [weak self, weak translator] loading, error in
            guard let self, let translator, self.meaningTranslator === translator else { return }
            self.onMeaningState?(loading, error)
        }
        onMeaningState?(true, nil)
        let key = apiKey
        Task { [weak self, weak translator] in
            guard let self, let translator else { return }
            do {
                try await translator.connect(key: key, targetLanguageCode: targetCode)
                guard self.meaningTranslator === translator else { translator.disconnect(); return }
                for chunk in self.replayAudio { translator.sendAudio(chunk) }
            } catch {
                guard self.meaningTranslator === translator else { return }
                translator.disconnect()
                self.onMeaningState?(false, error.localizedDescription)
            }
        }
    }

    private func startAudio() throws {
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let sourceFormat = input.inputFormat(forBus: 0)
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else { throw LiveTransport.TransportError.connection }
        input.installTap(onBus: 0, bufferSize: 1024, format: sourceFormat) { [weak self] buffer, _ in
            guard let self, !self.muted else { return }
            let ratio = targetFormat.sampleRate / max(sourceFormat.sampleRate, 1)
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio + 2)
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }
            var supplied = false
            var conversionError: NSError?
            converter.convert(to: converted, error: &conversionError) { _, status in
                if supplied { status.pointee = .noDataNow; return nil }
                supplied = true; status.pointee = .haveData; return buffer
            }
            guard conversionError == nil, converted.frameLength > 0,
                  let raw = converted.audioBufferList.pointee.mBuffers.mData else { return }
            let byteCount = Int(converted.frameLength) * Int(targetFormat.streamDescription.pointee.mBytesPerFrame)
            let data = Data(bytes: raw, count: byteCount)
            Task { @MainActor [weak self] in self?.sendAudio(data) }
        }
        let player = AVAudioPlayerNode()
        let outputFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: outputFormat)
        try engine.start()
        self.audioEngine = engine; self.player = player
    }

    private func stopAudio() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop(); audioEngine = nil
        player?.stop(); player = nil
        if ownsAudioActivation {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false)
            ownsAudioActivation = false
        }
    }

    private func sendAudio(_ data: Data) {
        guard !muted, !closing, socketReady, socket != nil else { return }
        inputLevel = min(1, Self.rms(data) * 7)
        onLevels?(inputLevel, player?.isPlaying == true ? 0.35 : 0)
        _ = sendJSONImmediately(["realtimeInput": ["audio": [
            "mimeType": "audio/pcm;rate=16000", "data": data.base64EncodedString()
        ]]])
    }

    private func sendHistory(_ history: [[String: Any]], socket: URLSessionWebSocketTask, generation: Int) {
        let turns = Self.historyTurns(history)
        guard !turns.isEmpty else { return }
        _ = sendJSONImmediately(["clientContent": ["turns": turns, "turnComplete": true]], socket: socket, generation: generation)
    }

    private static func historyTurns(_ history: [[String: Any]]) -> [[String: Any]] {
        history.compactMap { item -> [String: Any]? in
            guard let role = item["role"] as? String, let text = item["text"] as? String else { return nil }
            return ["role": role == "assistant" ? "model" : "user", "parts": [["text": text]]]
        }
    }

    private func sendJSONImmediately(_ object: [String: Any], socket expectedSocket: URLSessionWebSocketTask? = nil, generation expectedGeneration: Int? = nil) -> Bool {
        guard let socket, (expectedSocket == nil || socket === expectedSocket),
              (expectedGeneration == nil || connectionGeneration == expectedGeneration),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return false }
        let sendGeneration = connectionGeneration
        socket.send(.string(text)) { [weak self] error in
            guard let self, error != nil else { return }
            Task { @MainActor in
                if !self.closing, self.socket === socket, self.connectionGeneration == sendGeneration {
                    self.connectionEnded(generation: sendGeneration, socket: socket)
                }
            }
        }
        return true
    }

    private func sendControlMessage(_ message: ControlMessage) -> Bool {
        guard let socket,
              socketReady,
              inFlightControlMessage == nil,
              let data = try? JSONSerialization.data(withJSONObject: message.payload),
              let text = String(data: data, encoding: .utf8) else { return false }
        let generation = connectionGeneration
        inFlightControlMessage = InFlightControlMessage(message: message, socket: socket, generation: generation)
        socket.send(.string(text)) { [weak self] error in
            let succeeded = error == nil
            Task { @MainActor [weak self] in
                self?.completeControlMessage(id: message.id, socket: socket, generation: generation, succeeded: succeeded)
            }
        }
        return true
    }

    private func completeControlMessage(id: UUID, socket: URLSessionWebSocketTask, generation: Int, succeeded: Bool) {
        guard let inFlight = inFlightControlMessage,
              inFlight.message.id == id,
              inFlight.socket === socket,
              inFlight.generation == generation else { return }
        if !succeeded {
            connectionEnded(generation: generation, socket: socket)
            return
        }
        inFlightControlMessage = nil
        guard !closing, self.socket === socket, connectionGeneration == generation else { return }
        flushPendingControlMessages()
    }

    private func requeueInFlightControlMessage(socket: URLSessionWebSocketTask, generation: Int) {
        guard let inFlight = inFlightControlMessage,
              inFlight.socket === socket,
              inFlight.generation == generation else { return }
        inFlightControlMessage = nil
        pendingControlMessages.insert(inFlight.message, at: 0)
    }

    private func sendJSON(_ object: [String: Any], socket expectedSocket: URLSessionWebSocketTask? = nil, generation expectedGeneration: Int? = nil) async throws {
        guard let socket, (expectedSocket == nil || socket === expectedSocket),
              (expectedGeneration == nil || connectionGeneration == expectedGeneration),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { throw LiveTransport.TransportError.connection }
        try await socket.send(.string(text))
    }

    private func receiveLoop(socket: URLSessionWebSocketTask, generation: Int) async {
        while !Task.isCancelled {
            guard self.socket === socket, self.connectionGeneration == generation, !closing else { return }
            do {
                let message = try await socket.receive()
                guard self.socket === socket, self.connectionGeneration == generation else { return }
                receiveFrame(message, generation: generation)
            } catch {
                if self.socket === socket, self.connectionGeneration == generation, !closing {
                    connectionEnded(generation: generation, socket: socket)
                }
                return
            }
        }
    }

    private func receiveFrame(_ frame: URLSessionWebSocketTask.Message, generation: Int) {
        let data: Data
        switch frame {
        case .string(let text): data = Data(text.utf8)
        case .data(let bytes): data = bytes
        @unknown default: return
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        handle(json, generation: generation)
    }

    private func connectionEnded(generation: Int, socket expectedSocket: URLSessionWebSocketTask? = nil) {
        guard self.connectionGeneration == generation, !closing else { return }
        if let expectedSocket {
            requeueInFlightControlMessage(socket: expectedSocket, generation: generation)
        }
        socketReady = false
        if sessionResumptionHandle?.isEmpty == false {
            scheduleReconnect(after: 0)
        } else {
            fail("The Google AI Studio voice connection ended. Check your key and connection, then try again.")
        }
    }

    private func scheduleReconnect(after delay: TimeInterval) {
        guard !closing else { return }
        guard sessionResumptionHandle?.isEmpty == false else {
            fail("The Google AI Studio voice connection ended. Check your key and connection, then try again.")
            return
        }
        let deadline = Date().addingTimeInterval(max(0, delay))
        if let reconnectDeadline, reconnectTask != nil, deadline >= reconnectDeadline { return }
        reconnectTask?.cancel()
        reconnectDeadline = deadline
        let nanoseconds = UInt64(max(0, deadline.timeIntervalSinceNow) * 1_000_000_000)
        reconnectTask = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: nanoseconds) } catch { return }
            guard !Task.isCancelled else { return }
            await self?.reconnect()
        }
    }

    private func reconnect() async {
        reconnectTask = nil; reconnectDeadline = nil
        guard !closing, let handle = sessionResumptionHandle?.trimmingCharacters(in: .whitespacesAndNewlines), !handle.isEmpty else { return }
        if reconnectAttempts >= 5 {
            fail("The Google AI Studio voice connection could not be resumed. Check your connection, then try again.")
            return
        }
        reconnectAttempts += 1
        if let socket {
            requeueInFlightControlMessage(socket: socket, generation: connectionGeneration)
        }
        receiveTask?.cancel(); receiveTask = nil
        socket?.cancel(with: .normalClosure, reason: nil); socket = nil
        session?.invalidateAndCancel(); session = nil
        do {
            try await openSocket(resumptionHandle: handle)
        } catch {
            if !closing { scheduleReconnect(after: 1) }
        }
    }

    private func fail(_ message: String) {
        reconnectTask?.cancel(); reconnectTask = nil; reconnectDeadline = nil
        guard !closing else { return }
        onFailure?(message)
    }

    private func handle(_ json: [String: Any], generation: Int) {
        guard self.connectionGeneration == generation, !closing else { return }
        if let update = json["sessionResumptionUpdate"] as? [String: Any],
           let handle = update["newHandle"] as? String,
           !handle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            sessionResumptionHandle = handle
        }
        if let goAway = json["goAway"] as? [String: Any] {
            scheduleReconnect(after: Self.timeInterval(from: goAway["timeLeft"]))
            return
        }
        if json["setupComplete"] != nil {
            do {
                if audioEngine == nil { try startAudio() }
            } catch {
                socketReady = false
                onFailure?("The Google AI Studio microphone couldn’t start.")
                return
            }
            let firstSession = !sessionStarted
            if firstSession, activeResumptionHandle == nil, !pendingHistory.isEmpty, let socket {
                sendHistory(pendingHistory, socket: socket, generation: generation)
            }
            socketReady = true
            flushPendingControlMessages()
            reconnectAttempts = 0
            if firstSession {
                sessionStarted = true
                let session: [String: Any] = ["id": "gemini-live", "model": AIProvider.googleAIStudio.liveModel]
                onEvent?(["type": "mural.session.created", "session": session])
                onEvent?(["type": "session.started", "session": session])
            }
            return
        }
        if let error = json["error"] as? [String: Any] {
            let message = error["message"] as? String ?? "The Google AI Studio voice request failed."
            onFailure?(String(message.prefix(240)))
            return
        }
        if let toolCall = json["toolCall"] as? [String: Any],
           let calls = toolCall["functionCalls"] as? [[String: Any]] {
            let responses: [[String: Any]] = calls.compactMap { call in
                guard let name = call["name"] as? String, name == "propose_vocabulary" else { return nil }
                guard let id = call["id"] as? String, !id.isEmpty else {
                    vocabularyLog.notice("Vocabulary tool call has no response ID")
                    return nil
                }
                vocabularyLog.notice("Received Gemini Live vocabulary tool call")
                if let args = call["args"] as? [String: Any] {
                    onEvent?(["type": "session.vocabulary.proposed", "args": args])
                } else {
                    vocabularyLog.notice("Vocabulary tool call has no argument object")
                }
                return ["id": id, "name": name, "scheduling": "SILENT", "response": ["received": true]]
            }
            if !responses.isEmpty { _ = sendJSONImmediately(["toolResponse": ["functionResponses": responses]]) }
        }
        guard let content = json["serverContent"] as? [String: Any] else { return }
        if content["interrupted"] as? Bool == true {
            player?.stop()
            onLevels?(muted ? 0 : inputLevel, 0)
        }
        let modelParts = (content["modelTurn"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        let hasOutputAudio = modelParts.contains { part in
            guard let inline = part["inlineData"] as? [String: Any], let encoded = inline["data"] as? String else { return false }
            return Data(base64Encoded: encoded)?.isEmpty == false
        }
        let outputText = (content["outputTranscription"] as? [String: Any])?["text"] as? String
        if !outputTurnOpen && (hasOutputAudio || !(outputText?.isEmpty ?? true)) {
            outputTurnOpen = true
            replayAudio.removeAll(keepingCapacity: true); replayAudioBytes = 0
            onEvent?(["type": "session.assistant_output.started"])
        }
        let now = max(0, Int(Date().timeIntervalSince(connectedAt) * 1000))
        if let input = content["inputTranscription"] as? [String: Any], let text = input["text"] as? String, !text.isEmpty {
            onEvent?(["type": "session.input_transcript.delta", "event_id": UUID().uuidString, "delta": text, "start_ms": max(0, now - 1), "end_ms": now])
        }
        if let text = outputText, !text.isEmpty {
            onEvent?(["type": "session.output_transcript.delta", "event_id": UUID().uuidString, "delta": text, "start_ms": max(0, now - 1), "end_ms": now])
        }
        for part in modelParts {
            guard let inline = part["inlineData"] as? [String: Any], let encoded = inline["data"] as? String,
                  let data = Data(base64Encoded: encoded) else { continue }
            rememberOutputAudio(data)
            meaningTranslator?.sendAudio(data)
            playAudio(data)
        }
        if content["turnComplete"] as? Bool == true, outputTurnOpen {
            outputTurnOpen = false
            onEvent?(["type": "session.assistant_output.completed"])
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    func receivePreviewFrame(_ frame: URLSessionWebSocketTask.Message) {
        receiveFrame(frame, generation: connectionGeneration)
    }
    #endif

    private func flushPendingControlMessages() {
        guard socketReady, inFlightControlMessage == nil, let message = pendingControlMessages.first else { return }
        pendingControlMessages.removeFirst()
        if !sendControlMessage(message) {
            pendingControlMessages.insert(message, at: 0)
            socketReady = false
        }
    }

    private func playAudio(_ data: Data) {
        guard let player else { return }
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true)!
        let frames = AVAudioFrameCount(data.count / Int(format.streamDescription.pointee.mBytesPerFrame))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames), frames > 0,
              let destination = buffer.audioBufferList.pointee.mBuffers.mData else { return }
        data.copyBytes(to: destination.assumingMemoryBound(to: UInt8.self), count: data.count)
        buffer.frameLength = frames
        player.scheduleBuffer(buffer)
        if !player.isPlaying { player.play() }
        onLevels?(muted ? 0 : inputLevel, 0.35)
    }

    private func rememberOutputAudio(_ data: Data) {
        replayAudio.append(data); replayAudioBytes += data.count
        while replayAudioBytes > replayAudioLimit, !replayAudio.isEmpty {
            replayAudioBytes -= replayAudio.removeFirst().count
        }
    }

    private static func timeInterval(from value: Any?) -> TimeInterval {
        if let number = value as? NSNumber { return max(0, number.doubleValue) }
        guard let raw = value as? String else { return 0 }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text.hasSuffix("ms") { return max(0, (Double(String(text.dropLast(2))) ?? 0) / 1_000) }
        if text.hasSuffix("s") { return max(0, Double(String(text.dropLast())) ?? 0) }
        return max(0, Double(text) ?? 0)
    }

    private static func rms(_ data: Data) -> Double {
        guard data.count >= 2 else { return 0 }
        var total = 0.0
        data.withUnsafeBytes { raw in
            let samples = raw.bindMemory(to: Int16.self)
            for sample in samples { let value = Double(sample) / Double(Int16.max); total += value * value }
        }
        return sqrt(total / Double(max(1, data.count / 2)))
    }
}

/// Sends only Gemini 3.8's rendered speech to the dedicated audio-to-audio
/// translation model. Its generated audio is deliberately ignored; the
/// outputAudioTranscription stream is the subtitle text shown by Mural.
@MainActor final class GeminiLiveTranslateTransport {
    static let modelName = "gemini-3.5-live-translate-preview"
    private static let replayQueueLimit = 80

    var onText: ((String) -> Void)?
    var onState: ((Bool, String?) -> Void)?

    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var drainTask: Task<Void, Never>?
    private var connectionGeneration = 0
    private var socketReady = false
    private var closing = false
    private var pendingAudio: [Data] = []
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private var targetFormat: AVAudioFormat?

    func connect(key: String, targetLanguageCode: String) async throws {
        disconnect()
        closing = false
        guard let source = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true),
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: source, to: target) else {
            throw LiveTransport.TransportError.connection
        }
        sourceFormat = source; targetFormat = target; self.converter = converter
        connectionGeneration &+= 1
        let generation = connectionGeneration
        guard var components = URLComponents(string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent") else {
            throw LiveTransport.TransportError.connection
        }
        components.queryItems = [URLQueryItem(name: "key", value: key)]
        guard let url = components.url else { throw LiveTransport.TransportError.connection }
        let urlSession = URLSession(configuration: .ephemeral)
        session = urlSession
        let socket = urlSession.webSocketTask(with: url)
        self.socket = socket
        socket.resume()
        onState?(true, nil)
        try await send(Self.setupMessage(targetLanguageCode: targetLanguageCode), socket: socket)
        receiveTask = Task { [weak self] in await self?.receiveLoop(socket: socket, generation: generation) }
    }

    static func setupMessage(targetLanguageCode: String) -> [String: Any] {
        let name = MeaningLanguages.all.first { MeaningLanguages.liveTranslationCode(for: $0) == targetLanguageCode } ?? targetLanguageCode
        return ["setup": [
            "model": "models/\(modelName)",
            "systemInstruction": ["parts": [["text": "Translate the incoming spoken conversation into natural written \(name). Preserve its meaning, tone, and names." ]]],
            "inputAudioTranscription": [:],
            "outputAudioTranscription": [:],
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "translationConfig": ["targetLanguageCode": targetLanguageCode, "echoTargetLanguage": true]
            ]
        ]]
    }

    func sendAudio(_ audio24k: Data) {
        guard !closing, let converted = convert(audio24k), !converted.isEmpty else { return }
        pendingAudio.append(converted)
        if pendingAudio.count > Self.replayQueueLimit { pendingAudio.removeFirst(pendingAudio.count - Self.replayQueueLimit) }
        drainAudioQueue()
    }

    func endAudio() {
        guard !closing else { return }
        Task { [weak self] in
            guard let self, let socket = self.socket, self.socketReady else { return }
            try? await self.send(["realtimeInput": ["audioStreamEnd": true]], socket: socket)
        }
    }

    func disconnect() {
        connectionGeneration &+= 1
        closing = true; socketReady = false
        receiveTask?.cancel(); receiveTask = nil
        drainTask?.cancel(); drainTask = nil
        socket?.cancel(with: .normalClosure, reason: nil); socket = nil
        session?.invalidateAndCancel(); session = nil
        pendingAudio.removeAll(keepingCapacity: false)
        converter = nil; sourceFormat = nil; targetFormat = nil
    }

    private func convert(_ data: Data) -> Data? {
        guard let converter, let sourceFormat, let targetFormat,
              data.count.isMultiple(of: Int(sourceFormat.streamDescription.pointee.mBytesPerFrame)) else { return nil }
        let frameCount = AVAudioFrameCount(data.count / Int(sourceFormat.streamDescription.pointee.mBytesPerFrame))
        guard frameCount > 0,
              let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount),
              let inputMemory = input.audioBufferList.pointee.mBuffers.mData else { return nil }
        data.copyBytes(to: inputMemory.assumingMemoryBound(to: UInt8.self), count: data.count)
        input.frameLength = frameCount
        let capacity = AVAudioFrameCount(ceil(Double(frameCount) * targetFormat.sampleRate / sourceFormat.sampleRate) + 64)
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return nil }
        var supplied = false
        var conversionError: NSError?
        converter.convert(to: output, error: &conversionError) { _, status in
            guard !supplied else { status.pointee = .noDataNow; return nil }
            supplied = true; status.pointee = .haveData; return input
        }
        guard conversionError == nil, output.frameLength > 0,
              let outputMemory = output.audioBufferList.pointee.mBuffers.mData else { return nil }
        return Data(bytes: outputMemory, count: Int(output.frameLength) * Int(targetFormat.streamDescription.pointee.mBytesPerFrame))
    }

    private func drainAudioQueue() {
        guard socketReady, drainTask == nil, let socket else { return }
        let generation = connectionGeneration
        drainTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, !self.pendingAudio.isEmpty,
                  self.socket === socket, self.connectionGeneration == generation, !self.closing {
                let audio = self.pendingAudio.removeFirst()
                do {
                    try await self.send(["realtimeInput": ["audio": [
                        "mimeType": "audio/pcm;rate=16000", "data": audio.base64EncodedString()
                    ]]], socket: socket)
                } catch {
                    self.fail("Gemini Live Translate lost its connection. Try meaning again.")
                    break
                }
            }
            self.drainTask = nil
            if !self.pendingAudio.isEmpty { self.drainAudioQueue() }
        }
    }

    private func send(_ object: [String: Any], socket: URLSessionWebSocketTask) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        guard let text = String(data: data, encoding: .utf8) else { throw LiveTransport.TransportError.connection }
        try await socket.send(.string(text))
    }

    private func receiveLoop(socket: URLSessionWebSocketTask, generation: Int) async {
        while !Task.isCancelled, self.socket === socket, connectionGeneration == generation, !closing {
            do {
                let message = try await socket.receive()
                guard self.socket === socket, connectionGeneration == generation, !closing else { return }
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let received): data = received
                @unknown default: continue
                }
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if json["setupComplete"] != nil {
                    socketReady = true; onState?(false, nil); drainAudioQueue()
                    continue
                }
                if let error = json["error"] as? [String: Any] {
                    fail(String((error["message"] as? String ?? "Gemini Live Translate is unavailable.").prefix(240)))
                    return
                }
                if let content = json["serverContent"] as? [String: Any],
                   let output = content["outputTranscription"] as? [String: Any],
                   let text = output["text"] as? String, !text.isEmpty {
                    onText?(text)
                }
            } catch {
                if self.socket === socket, connectionGeneration == generation, !closing {
                    fail("Gemini Live Translate lost its connection. Try meaning again.")
                }
                return
            }
        }
    }

    private func fail(_ message: String) {
        guard !closing else { return }
        closing = true; socketReady = false
        receiveTask?.cancel(); receiveTask = nil
        drainTask?.cancel(); drainTask = nil
        socket?.cancel(with: .goingAway, reason: nil); socket = nil
        session?.invalidateAndCancel(); session = nil
        onState?(false, message)
    }
}
