import QtQuick

QtObject {
    function buildEndpoint(model: AiModel): string { throw new Error("Not implemented") }
    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) { throw new Error("Not implemented") }
    function buildAuthorizationHeader(apiKeyEnvVarName: string): string { throw new Error("Not implemented") }
    // curl reads the key header from a bash pipe, so the key never shows up in curl's argv
    function secretHeaderArgs(apiKeyEnvVarName: string, keyHeaderPrefix: string, otherHeaders: list<string>): string {
        const extra = (otherHeaders ?? []).map(h => `header = "${h}"\\n`).join("");
        return `-K <(printf 'header = "${keyHeaderPrefix}%s"\\n${extra}' "$\{${apiKeyEnvVarName}\}")`;
    }
    function parseResponseLine(line: string, message: AiMessageData) { throw new Error("Not implemented") }
    function onRequestFinished(message: AiMessageData): var { return {} } // Default: no special handling
    function reset() { } // Reset any internal state if needed
    function buildScriptFileSetup(filePath) { return "" } // Default: no setup
    function finalizeScriptContent(scriptContent: string): string { return scriptContent } // Optionally modify/finalize script
}
