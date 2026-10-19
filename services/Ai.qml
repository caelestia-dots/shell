pragma Singleton
pragma ComponentBehavior: Bound

import qs.utils
import qs.utils
import Caelestia.Config
import Caelestia.I18n
import Caelestia
import Quickshell
import Quickshell.Io
import QtQuick
import "ai"

/**
 * Basic service to handle LLM chats. Supports Google's and OpenAI's API formats.
 * Supports Gemini and OpenAI models.
 * Limitations:
 * - For now functions only work with Gemini API format
 */
Singleton {
    id: root

    property Component aiMessageComponent: AiMessageData {}
    property Component aiModelComponent: AiModel {}
    property Component geminiApiStrategy: GeminiApiStrategy {}
    property Component openaiApiStrategy: OpenAiApiStrategy {}
    property Component mistralApiStrategy: MistralApiStrategy {}
    property Component anthropicApiStrategy: AnthropicApiStrategy {}
    property Component cliApiStrategy: CliApiStrategy {}
    readonly property string interfaceRole: "interface"
    readonly property string apiKeyEnvVarName: "API_KEY"

    signal responseFinished()
    signal failed()
    signal messageUpdated(string messageId)
    signal messagesChanged()

    // Utility functions (inlined to avoid import issues)
    function shellSingleQuoteEscape(str) {
        return String(str).replace(/'/g, "'\\''");
    }

    function trimFileProtocol(str) {
        if (typeof str !== "string") return "";
        return String(str).replace(/^file:\/\//, "");
    }

    function toPlainObject(qtObj) {
        if (qtObj === null || typeof qtObj !== "object") return qtObj;
        if (Array.isArray(qtObj)) {
            return qtObj.map(function(item) { return toPlainObject(item); });
        }
        var obj = {};
        for (var key in qtObj) {
            if (qtObj.hasOwnProperty(key) && typeof qtObj[key] !== "function") {
                obj[key] = toPlainObject(qtObj[key]);
            }
        }
        return obj;
    }

    property string promptOverride: ""
    property string persona: ""
    readonly property var personas: ({
            "coder": "Act as a senior software engineer. Prefer working code, be precise and brief, mention edge cases only when they matter.",
            "tutor": "Act as a patient tutor. Explain step by step with simple words and small examples, then check understanding.",
            "brief": "Answer in as few words as possible. No preamble, no filler.",
            "translator": "Act as a translator. Detect the language of each message and translate it to English (or to the language the user names). Output only the translation.",
            "editor": "Act as a writing editor. Improve clarity and tone of the user's text, keep their meaning, and show the revised text first."
        })
    readonly property bool busy: requester.running || commandExecutionProc.running || fileSearchProc.running
    property bool awaiting: false
    property var memory: []
    // price per 1M tokens {input, output}, keyed by model id; set with /price
    property var prices: ({})
    property real sessionCost: 0
    // Anthropic list prices per 1M tokens (platform.claude.com pricing page, checked 2026-10-14). Haiku is the <=100k-token tier. /price overrides these.
    readonly property var defaultPrices: ({
            "claude-fable-5-1": {input: 10, output: 50},
            "claude-opus-5-5": {input: 4, output: 20},
            "claude-sonnet-5-5": {input: 2, output: 10},
            "claude-haiku-5-5": {input: 0.10, output: 0.50}
        })
    readonly property var price: prices[currentModelId] ?? defaultPrices[currentModelId] ?? null
    property list<var> searchHits: []
    property string systemPrompt: {
        let prompt = (root.promptOverride || (GlobalConfig.ai?.systemPrompt ?? "")) + (root.personas[root.persona] ? "\n\n" + root.personas[root.persona] : "") + (root.memory.length ? "\n\nThings you know about the user (use them when relevant):\n- " + root.memory.join("\n- ") : "");
        for (let key in root.promptSubstitutions) {
            // prompt = prompt.replaceAll(key, root.promptSubstitutions[key]);
            // QML/JS doesn't support replaceAll, so use split/join
            prompt = prompt.split(key).join(root.promptSubstitutions[key]);
        }
        return prompt;
    }
    // property var messages: []
    property var messageIDs: []
    property var messageByID: ({})
    readonly property var apiKeys: KeyringStorage.keyringData?.apiKeys ?? {}
    readonly property var apiKeysLoaded: KeyringStorage.loaded
    readonly property bool currentModelHasApiKey: {
        const model = models[currentModelId];
        if (!model || !model.requires_key) return true;
        if (!apiKeysLoaded) return false;
        const key = apiKeys[model.key_id];
        return (key?.length > 0);
    }
    property var postResponseHook
    property real temperature: GlobalConfig.ai?.temperature ?? 0.5
    property QtObject tokenCount: QtObject {
        property int input: -1
        property int output: -1
        property int total: -1
    }

    function idForMessage(message) {
        // Generate a unique ID using timestamp and random value
        return Date.now().toString(36) + Math.random().toString(36).substr(2, 8);
    }

    function safeModelName(modelName) {
        return modelName.replace(/:/g, "_").replace(/ /g, "-").replace(/\//g, "-")
    }

    property list<var> defaultPrompts: []
    property list<var> userPrompts: []
    property list<var> promptFiles: [...defaultPrompts, ...userPrompts]
    property list<var> savedChats: []

    property var promptSubstitutions: {
        "{DISTRO}": SystemInfo.distroName,
        "{DATETIME}": `${DateTimeInfo.time}, ${DateTimeInfo.collapsedCalendarFormat}`,
        "{WINDOWCLASS}": Hypr.activeWindow?.class ?? "Unknown",
        "{DE}": `${SystemInfo.desktopEnvironment} (${SystemInfo.windowingSystem})` 
    }

    // Gemini: https://ai.google.dev/gemini-api/docs/function-calling
    // OpenAI: https://platform.openai.com/docs/guides/function-calling
    property string currentTool: Config?.ai?.tool ?? "search"
    // Model key whose API key has no search-grounding quota (e.g. Gemini 3.x free tier); requests to it skip the search tool
    property string searchUnavailableFor: ""

    function isQuotaError(text: string): bool {
        return /"status"\s*:\s*"RESOURCE_EXHAUSTED"/.test(text);
    }

    Timer {
        id: searchRecovery

        interval: 10 * 60 * 1000
        onTriggered: root.searchUnavailableFor = ""
    }
    function withLocalTools(t) {
        t.gemini.functions[0].functionDeclarations.push(...localTools.geminiDecls());
        t.openai.functions.push(...localTools.openaiFns());
        t.mistral.functions.push(...localTools.openaiFns());
        return t;
    }
    LocalTools { id: localTools }
    property var tools: withLocalTools({
        "gemini": {
            "functions": [{"functionDeclarations": [
                {
                    "name": "switch_to_search_mode",
                    "description": "Search the web",
                },
                {
                    "name": "get_shell_config",
                    "description": "Get the desktop shell config file contents",
                },
                {
                    "name": "set_shell_config",
                    "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                    "parameters": {
                        "type": "object",
                        "properties": {
                            "key": {
                                "type": "string",
                                "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                            },
                            "value": {
                                "type": "string",
                                "description": "The value to set, e.g. `true`"
                            }
                        },
                        "required": ["key", "value"]
                    }
                },
                {
                    "name": "run_shell_command",
                    "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                    "parameters": {
                        "type": "object",
                        "properties": {
                            "command": {
                                "type": "string",
                                "description": "The bash command to run",
                            },
                        },
                        "required": ["command"]
                    }
                },
            ]}],
            "search": [{
                "google_search": {}
            }],
            "none": []
        },
        "openai": {
            "functions": [
                {
                    "type": "function",
                    "function": {
                        "name": "get_shell_config",
                        "description": "Get the desktop shell config file contents",
                        "parameters": {}
                    },
                },
                {
                    "type": "function",
                    "function": {
                        "name": "set_shell_config",
                        "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "key": {
                                    "type": "string",
                                    "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                                },
                                "value": {
                                    "type": "string",
                                    "description": "The value to set, e.g. `true`"
                                }
                            },
                            "required": ["key", "value"]
                        }
                    }
                },
                {
                    "type": "function",
                    "function": {
                        "name": "run_shell_command",
                        "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "command": {
                                    "type": "string",
                                    "description": "The bash command to run",
                                },
                            },
                            "required": ["command"]
                        }
                    },
                },
            ],
            "search": [],
            "none": [],
        },
        "mistral": {
            "functions": [
                {
                    "type": "function",
                    "function": {
                        "name": "get_shell_config",
                        "description": "Get the desktop shell config file contents",
                        "parameters": {}
                    },
                },
                {
                    "type": "function",
                    "function": {
                        "name": "set_shell_config",
                        "description": "Set a field in the desktop graphical shell config file. Must only be used after `get_shell_config`.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "key": {
                                    "type": "string",
                                    "description": "The key to set, e.g. `bar.borderless`. MUST NOT BE GUESSED, use `get_shell_config` to see what keys are available before setting.",
                                },
                                "value": {
                                    "type": "string",
                                    "description": "The value to set, e.g. `true`"
                                }
                            },
                            "required": ["key", "value"]
                        }
                    }
                },
                {
                    "type": "function",
                    "function": {
                        "name": "run_shell_command",
                        "description": "Run a shell command in bash and get its output. Use this only for quick commands that don't require user interaction. For commands that require interaction, ask the user to run manually instead.",
                        "parameters": {
                            "type": "object",
                            "properties": {
                                "command": {
                                    "type": "string",
                                    "description": "The bash command to run",
                                },
                            },
                            "required": ["command"]
                        }
                    },
                },
            ],
            "search": [],
            "none": [],
        },
        "anthropic": {
            "none": [],
        },
        "claude-cli": {
            "none": [],
        },
        "codex-cli": {
            "none": [],
        }
    })
    property list<var> availableTools: Object.keys(root.tools[models[currentModelId]?.api_format] ?? {})
    property var toolDescriptions: {
        "functions": qsTr("Commands, edit configs, search.\nTakes an extra turn to switch to search mode if that's needed"),
        "search": qsTr("Gives the model search capabilities (immediately)"),
        "none": qsTr("Disable tools")
    }

    // Model properties:
    // - name: Name of the model
    // - icon: Icon name of the model
    // - description: Description of the model
    // - endpoint: Endpoint of the model
    // - model: Model name of the model
    // - requires_key: Whether the model requires an API key
    // - key_id: The identifier of the API key. Use the same identifier for models that can be accessed with the same key.
    // - key_get_link: Link to get an API key
    // - key_get_description: Description of pricing and how to get an API key
    // - api_format: The API format of the model. Can be "openai" or "gemini". Default is "openai".
    // - extraParams: Extra parameters to be passed to the model. This is a JSON object.
    property var models: GlobalConfig.ai.policies.restrictOnlineModels === 2 ? {} : {
        "gemini-3.8-flash": aiModelComponent.createObject(this, {
            "name": "Gemini 3.8 Flash",
            "icon": "google-gemini-symbolic",
            "description": qsTr("Online | Google's model\nFast and smart, built for coding and agentic work"),
            "homepage": "https://aistudio.google.com",
            "endpoint": "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash:streamGenerateContent",
            "model": "gemini-3.8-flash",
            "requires_key": true,
            "key_id": "gemini",
            "key_get_link": "https://aistudio.google.com/app/apikey",
            "key_get_description": qsTr("**Pricing**: free tier with rate limits, paid tiers available. See https://ai.google.dev/pricing\n\n**Instructions**: Log into Google account, allow AI Studio to create Google Cloud project or whatever it asks, go back and click Get API key"),
            "api_format": "gemini",
        }),
        "gemini-3.1-pro": aiModelComponent.createObject(this, {
            "name": "Gemini 3.1 Pro",
            "icon": "google-gemini-symbolic",
            "description": qsTr("Online | Google's model\nAdvanced reasoning and complex problem solving (preview)"),
            "homepage": "https://aistudio.google.com",
            "endpoint": "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.1-pro-preview:streamGenerateContent",
            "model": "gemini-3.1-pro-preview",
            "requires_key": true,
            "key_id": "gemini",
            "key_get_link": "https://aistudio.google.com/app/apikey",
            "key_get_description": qsTr("**Pricing**: free tier with rate limits, paid tiers available. See https://ai.google.dev/pricing\n\n**Instructions**: Log into Google account, allow AI Studio to create Google Cloud project or whatever it asks, go back and click Get API key"),
            "api_format": "gemini",
        }),
        "gemini-3.5-flash-lite": aiModelComponent.createObject(this, {
            "name": "Gemini 3.5 Flash-Lite",
            "icon": "google-gemini-symbolic",
            "description": qsTr("Online | Google's model\nFastest and cheapest, for high-throughput tasks"),
            "homepage": "https://aistudio.google.com",
            "endpoint": "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:streamGenerateContent",
            "model": "gemini-3.5-flash-lite",
            "requires_key": true,
            "key_id": "gemini",
            "key_get_link": "https://aistudio.google.com/app/apikey",
            "key_get_description": qsTr("**Pricing**: free tier with rate limits, paid tiers available. See https://ai.google.dev/pricing\n\n**Instructions**: Log into Google account, allow AI Studio to create Google Cloud project or whatever it asks, go back and click Get API key"),
            "api_format": "gemini",
        }),
        "claude-sonnet-5-5": aiModelComponent.createObject(this, {
            "name": "Claude Sonnet 5.5",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Online | Anthropic's model\nBest mix of speed and intelligence for everyday chat and coding"),
            "homepage": "https://www.anthropic.com/claude",
            "endpoint": "https://api.anthropic.com/v1/messages",
            "model": "claude-sonnet-5-5",
            "requires_key": true,
            "key_id": "anthropic",
            "key_get_link": "https://console.anthropic.com/settings/keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the Anthropic Console, go to API keys, click Create Key"),
            "api_format": "anthropic",
        }),
        "claude-opus-5-5": aiModelComponent.createObject(this, {
            "name": "Claude Opus 5.5",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Online | Anthropic's model\nLong-running agentic coding and knowledge work"),
            "homepage": "https://www.anthropic.com/claude",
            "endpoint": "https://api.anthropic.com/v1/messages",
            "model": "claude-opus-5-5",
            "requires_key": true,
            "key_id": "anthropic",
            "key_get_link": "https://console.anthropic.com/settings/keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the Anthropic Console, go to API keys, click Create Key"),
            "api_format": "anthropic",
        }),
        "claude-haiku-5-5": aiModelComponent.createObject(this, {
            "name": "Claude Haiku 5.5",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Online | Anthropic's model\nFastest and cheapest Claude model"),
            "homepage": "https://www.anthropic.com/claude",
            "endpoint": "https://api.anthropic.com/v1/messages",
            "model": "claude-haiku-5-5",
            "requires_key": true,
            "key_id": "anthropic",
            "key_get_link": "https://console.anthropic.com/settings/keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the Anthropic Console, go to API keys, click Create Key"),
            "api_format": "anthropic",
        }),
        "claude-fable-5-1": aiModelComponent.createObject(this, {
            "name": "Claude Fable 5.1",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Online | Anthropic's model\nMost capable Claude model for demanding reasoning, slower and pricier"),
            "homepage": "https://www.anthropic.com/claude",
            "endpoint": "https://api.anthropic.com/v1/messages",
            "model": "claude-fable-5-1",
            "requires_key": true,
            "key_id": "anthropic",
            "key_get_link": "https://console.anthropic.com/settings/keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the Anthropic Console, go to API keys, click Create Key"),
            "api_format": "anthropic",
        }),
        "claude-cli-sonnet": aiModelComponent.createObject(this, {
            "name": "Claude Sonnet",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Subscription | Runs the claude CLI, no API key needed"),
            "model": "sonnet",
            "requires_key": false,
            "key_id": "claude-cli",
            "api_format": "claude-cli",
        }),
        "claude-cli-opus": aiModelComponent.createObject(this, {
            "name": "Claude Opus",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Subscription | Runs the claude CLI\nMost capable, uses your limit faster"),
            "model": "opus",
            "requires_key": false,
            "key_id": "claude-cli",
            "api_format": "claude-cli",
        }),
        "claude-cli-haiku": aiModelComponent.createObject(this, {
            "name": "Claude Haiku",
            "icon": "anthropic-symbolic",
            "description": Tr.tr("Subscription | Runs the claude CLI\nFastest"),
            "model": "haiku",
            "requires_key": false,
            "key_id": "claude-cli",
            "api_format": "claude-cli",
        }),
        "codex-cli": aiModelComponent.createObject(this, {
            "name": "Codex",
            "icon": "openai-symbolic",
            "description": Tr.tr("Subscription | Runs the codex CLI with its default model"),
            "model": "",
            "requires_key": false,
            "key_id": "codex-cli",
            "api_format": "codex-cli",
        }),
        "openai-gpt-6-sol": aiModelComponent.createObject(this, {
            "name": "GPT-6.1 Sol",
            "icon": "openai-symbolic",
            "description": Tr.tr("Online | OpenAI's model\nNear-flagship performance at a lower cost"),
            "homepage": "https://platform.openai.com",
            "endpoint": "https://api.openai.com/v1/chat/completions",
            "model": "gpt-6.1-sol",
            "requires_key": true,
            "key_id": "openai",
            "key_get_link": "https://platform.openai.com/api-keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the OpenAI platform, go to API keys, click Create new secret key"),
            "api_format": "openai",
            "extraParams": {"temperature": 1},
        }),
        "openai-gpt-6-astra": aiModelComponent.createObject(this, {
            "name": "GPT-6 Astra",
            "icon": "openai-symbolic",
            "description": Tr.tr("Online | OpenAI's model\nMost capable model for the most demanding work"),
            "homepage": "https://platform.openai.com",
            "endpoint": "https://api.openai.com/v1/chat/completions",
            "model": "gpt-6-astra",
            "requires_key": true,
            "key_id": "openai",
            "key_get_link": "https://platform.openai.com/api-keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the OpenAI platform, go to API keys, click Create new secret key"),
            "api_format": "openai",
            "extraParams": {"temperature": 1},
        }),
        "openai-gpt-6-luna": aiModelComponent.createObject(this, {
            "name": "GPT-6 Luna",
            "icon": "openai-symbolic",
            "description": Tr.tr("Online | OpenAI's model\nMost efficient, for focused high-volume tasks"),
            "homepage": "https://platform.openai.com",
            "endpoint": "https://api.openai.com/v1/chat/completions",
            "model": "gpt-6-luna",
            "requires_key": true,
            "key_id": "openai",
            "key_get_link": "https://platform.openai.com/api-keys",
            "key_get_description": Tr.tr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the OpenAI platform, go to API keys, click Create new secret key"),
            "api_format": "openai",
            "extraParams": {"temperature": 1},
        }),
        "mistral-medium-3-5": aiModelComponent.createObject(this, {
            "name": "Mistral Medium 3.5",
            "icon": "mistral-symbolic",
            "description": qsTr("Online | %1's model\nFrontier-class multimodal model for agentic and coding work").arg("Mistral"),
            "homepage": "https://docs.mistral.ai/getting-started/models",
            "endpoint": "https://api.mistral.ai/v1/chat/completions",
            "model": "mistral-medium-3-5-26-04",
            "requires_key": true,
            "key_id": "mistral",
            "key_get_link": "https://console.mistral.ai/api-keys",
            "key_get_description": qsTr("**Instructions**: Log into Mistral account, go to Keys on the sidebar, click Create new key"),
            "api_format": "mistral",
        }),
        "mistral-large-4": aiModelComponent.createObject(this, {
            "name": "Mistral Large 4",
            "icon": "mistral-symbolic",
            "description": qsTr("Online | %1's model\nOpen-weight general-purpose multimodal model").arg("Mistral"),
            "homepage": "https://docs.mistral.ai/getting-started/models",
            "endpoint": "https://api.mistral.ai/v1/chat/completions",
            "model": "mistral-large-4",
            "requires_key": true,
            "key_id": "mistral",
            "key_get_link": "https://console.mistral.ai/api-keys",
            "key_get_description": qsTr("**Instructions**: Log into Mistral account, go to Keys on the sidebar, click Create new key"),
            "api_format": "mistral",
        }),
        "mistral-small-4": aiModelComponent.createObject(this, {
            "name": "Mistral Small 4",
            "icon": "mistral-symbolic",
            "description": qsTr("Online | %1's model\nEfficient model unifying instruct, reasoning and coding").arg("Mistral"),
            "homepage": "https://docs.mistral.ai/getting-started/models",
            "endpoint": "https://api.mistral.ai/v1/chat/completions",
            "model": "mistral-small-4-0-26-03",
            "requires_key": true,
            "key_id": "mistral",
            "key_get_link": "https://console.mistral.ai/api-keys",
            "key_get_description": qsTr("**Instructions**: Log into Mistral account, go to Keys on the sidebar, click Create new key"),
            "api_format": "mistral",
        }),
        "openrouter-deepseek-v4-1-flash": aiModelComponent.createObject(this, {
            "name": "DeepSeek V4.1 Flash",
            "icon": "deepseek-symbolic",
            "description": qsTr("Online via %1 | %2's model\nVery cheap and fast").arg("OpenRouter").arg("DeepSeek"),
            "homepage": "https://openrouter.ai/deepseek/deepseek-v4.1-flash",
            "endpoint": "https://openrouter.ai/api/v1/chat/completions",
            "model": "deepseek/deepseek-v4.1-flash",
            "requires_key": true,
            "key_id": "openrouter",
            "key_get_link": "https://openrouter.ai/settings/keys",
            "key_get_description": qsTr("**Pricing**: pay as you go, very cheap. Data use policy varies depending on your OpenRouter account settings.\n\n**Instructions**: Log into OpenRouter account, go to Keys on the topright menu, click Create API Key"),
        }),
        "xai-grok-4-7": aiModelComponent.createObject(this, {
            "name": "Grok 4.7",
            "icon": "xai-symbolic",
            "description": qsTr("Online | xAI's model\nFlagship model for coding and knowledge work"),
            "homepage": "https://docs.x.ai/docs/models",
            "endpoint": "https://api.x.ai/v1/chat/completions",
            "model": "grok-4.7",
            "requires_key": true,
            "key_id": "xai",
            "key_get_link": "https://console.x.ai",
            "key_get_description": qsTr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the xAI console, go to API Keys, click Create API key"),
            "api_format": "openai",
        }),
        "xai-grok-4-3": aiModelComponent.createObject(this, {
            "name": "Grok 4.3",
            "icon": "xai-symbolic",
            "description": qsTr("Online | xAI's model\nCheaper, 1M context window"),
            "homepage": "https://docs.x.ai/docs/models",
            "endpoint": "https://api.x.ai/v1/chat/completions",
            "model": "grok-4.3",
            "requires_key": true,
            "key_id": "xai",
            "key_get_link": "https://console.x.ai",
            "key_get_description": qsTr("**Pricing**: pay as you go.\n\n**Instructions**: Log into the xAI console, go to API Keys, click Create API key"),
            "api_format": "openai",
        }),
    }
    property var modelList: Object.keys(root.models)
    readonly property var providerNames: ({
        "anthropic": "Claude",
        "claude-cli": "Claude CLI",
        "codex-cli": "Codex CLI",
        "gemini": "Gemini",
        "openai": "OpenAI",
        "ollama": "Ollama",
        "mistral": "Mistral",
        "openrouter": "OpenRouter",
        "xai": "Grok"
    })
    readonly property string currentProvider: providerOf(currentModelId)
    readonly property var providers: modelList.map(id => providerOf(id)).filter((p, i, all) => p && all.indexOf(p) === i)
    property var currentModelId: modelList.includes(GlobalConfig.ai?.model) ? GlobalConfig.ai.model : modelList[0]

    property var apiStrategies: {
        "openai": openaiApiStrategy.createObject(this),
        "gemini": geminiApiStrategy.createObject(this),
        "mistral": mistralApiStrategy.createObject(this),
        "anthropic": anthropicApiStrategy.createObject(this),
        "claude-cli": cliApiStrategy.createObject(this, {"flavor": "claude"}),
        "codex-cli": cliApiStrategy.createObject(this, {"flavor": "codex"}),
    }
    property ApiStrategy currentApiStrategy: apiStrategies[models[currentModelId]?.api_format || "openai"]

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", "-m", "700", `${Paths.runtime}/ai`]);
        setModel(currentModelId, false, false); // Do necessary setup for model
        if (root.messageIDs.length === 0) root.loadChat("lastSession");
        // Load extra models from config
        (Config?.ai?.extraModels ?? []).forEach(model => {
            const safeModelName = root.safeModelName(model["model"]);
            root.addModel(safeModelName, model)
        });
    }

    property string requestScriptFilePath: `${Paths.runtime}/ai/request.sh`
    property string pendingFilePath: ""

    function guessModelLogo(model) {
        if (model.includes("llama")) return "ollama-symbolic";
        if (model.includes("gemma")) return "google-gemini-symbolic";
        if (model.includes("deepseek")) return "deepseek-symbolic";
        if (/^phi\d*:/i.test(model)) return "microsoft-symbolic";
        return "ollama-symbolic";
    }

    function guessModelName(model) {
        const replaced = model.replace(/-/g, ' ').replace(/:/g, ' ');
        let words = replaced.split(' ');
        words[words.length - 1] = words[words.length - 1].replace(/(\d+)b$/, (_, num) => `${num}B`)
        words = words.map((word) => {
            return (word.charAt(0).toUpperCase() + word.slice(1))
        });
        if (words[words.length - 1] === "Latest") words.pop();
        else words[words.length - 1] = `(${words[words.length - 1]})`; // Surround the last word with square brackets
        const result = words.join(' ');
        return result;
    }

    function addModel(modelName, data) {
        root.models[modelName] = aiModelComponent.createObject(this, data);
    }

    function refreshOllama() {
        if (!getOllamaModels.running) getOllamaModels.running = true;
    }

    Process {
        id: getOllamaModels
        running: true
        command: ["bash", "-c", `${Paths.aiScripts}/ai/show-installed-ollama-models.sh`.replace(/file:\/\//, "")]
        stdout: SplitParser {
            onRead: data => {
                try {
                    if (data.length === 0) return;
                    const dataJson = JSON.parse(data);
                    const installed = dataJson.map(model => root.safeModelName(model));
                    Object.keys(root.models).forEach(id => {
                        if (root.models[id].endpoint === "http://localhost:11434/v1/chat/completions" && !installed.includes(id)) {
                            root.models[id].destroy();
                            delete root.models[id];
                        }
                    });
                    dataJson.forEach(model => {
                        const safeModelName = root.safeModelName(model);
                        if (root.models[safeModelName])
                            return;
                        root.addModel(safeModelName, {
                            "name": guessModelName(model),
                            "icon": guessModelLogo(model),
                            "description": qsTr("Local Ollama model | %1").arg(model),
                            "homepage": `https://ollama.com/library/${model}`,
                            "endpoint": "http://localhost:11434/v1/chat/completions",
                            "model": model,
                            "requires_key": false,
                        })
                    });

                    root.modelList = Object.keys(root.models);
                    if (!root.models[root.currentModelId])
                        root.currentModelId = root.modelList[0];

                } catch (e) {
                    console.log("Could not fetch Ollama models:", e);
                }
            }
        }
    }

    Process {
        id: getDefaultPrompts
        running: true
        command: ["ls", "-1", Paths.aiPromptsDefault]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.length === 0) return;
                root.defaultPrompts = text.split("\n")
                    .filter(fileName => fileName.endsWith(".md") || fileName.endsWith(".txt"))
                    .map(fileName => `${Paths.aiPromptsDefault}/${fileName}`)
            }
        }
    }

    Process {
        id: getUserPrompts
        running: true
        command: ["ls", "-1", Paths.aiPromptsUser]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.length === 0) return;
                root.userPrompts = text.split("\n")
                    .filter(fileName => fileName.endsWith(".md") || fileName.endsWith(".txt"))
                    .map(fileName => `${Paths.aiPromptsUser}/${fileName}`)
            }
        }
    }

    Process {
        id: getSavedChats
        running: true
        command: ["ls", "-1", Paths.aiChats]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.length === 0) return;
                root.savedChats = text.split("\n")
                    .filter(fileName => fileName.endsWith(".json"))
                    .map(fileName => `${Paths.aiChats}/${fileName}`)
            }
        }
    }

    FileView {
        id: promptLoader
        watchChanges: false;
        onLoadedChanged: {
            if (!promptLoader.loaded) return;
            GlobalConfig.ai.systemPrompt = promptLoader.text();
            root.addMessage(qsTr("Loaded the following system prompt\n\n---\n\n%1").arg(GlobalConfig.ai.systemPrompt), root.interfaceRole);
        }
    }

    function printPrompt() {
        root.addMessage(qsTr("The current system prompt is\n\n---\n\n%1").arg(GlobalConfig.ai.systemPrompt), root.interfaceRole);
    }

    function loadPrompt(filePath) {
        promptLoader.path = "" // Unload
        promptLoader.path = filePath; // Load
        promptLoader.reload();
    }

    function addMessage(message, role) {
        if (message.length === 0) return;
        const id = idForMessage(null);
        const aiMessage = aiMessageComponent.createObject(root, {
            "id": id,
            "role": role,
            "content": message,
            "rawContent": message,
            "thinking": false,
            "done": true,
        });
        root.messageByID[id] = aiMessage;
        root.messageIDs = [...root.messageIDs, id];
        root.messagesChanged();
    }

    function removeMessage(index) {
        if (index < 0 || index >= messageIDs.length) return;
        const id = root.messageIDs[index];
        root.messageIDs.splice(index, 1);
        root.messageIDs = [...root.messageIDs];
        delete root.messageByID[id];
    }

    function addApiKeyAdvice(model) {
        root.addMessage(
            qsTr('To set an API key, pass it with the %4 command\n\nTo view the key, pass "get" with the command<br/>\n\n### For %1:\n\n**Link**: %2\n\n%3')
                .arg(model.name).arg(model.key_get_link).arg(model.key_get_description ?? qsTr("<i>No further instruction provided</i>")).arg("/key"), 
            Ai.interfaceRole
        );
    }

    function providerOf(modelId) {
        const model = models[modelId];
        return !model ? "" : model.key_id || "ollama";
    }

    function modelsOf(provider) {
        return modelList.filter(id => providerOf(id) === provider);
    }

    function setProvider(provider) {
        const first = modelsOf(provider)[0];
        if (first) setModel(first);
    }

    function getModel() {
        return models[currentModelId];
    }

    function setModel(modelId, feedback = true, setPersistentState = true) {
        if (!modelId) modelId = ""
        modelId = modelId.toLowerCase()
        if (modelList.indexOf(modelId) !== -1) {
            const model = models[modelId]
            // Fetch API keys if needed
            if (model?.requires_key) KeyringStorage.fetchKeyringData();
            // See if policy prevents online models
            if (GlobalConfig.ai.policies.restrictOnlineModels === 2 && !model.endpoint.includes("localhost")) {
                root.addMessage(
                    qsTr("Online models disallowed\n\nControlled by `policies.ai` config option"),
                    root.interfaceRole
                );
                return;
            }
            if (setPersistentState) GlobalConfig.ai.model = modelId;
            if (feedback) root.addMessage(qsTr("Model set to %1").arg(model.name), root.interfaceRole);
            if (model.requires_key) {
                // If key not there show advice
                if (root.apiKeysLoaded && (!root.apiKeys[model.key_id] || root.apiKeys[model.key_id].length === 0)) {
                    root.addApiKeyAdvice(model)
                }
            }
        } else {
            if (feedback) root.addMessage(qsTr("Invalid model. Supported: \n```\n") + modelList.join("\n```\n```\n"), Ai.interfaceRole) + "\n```"
        }
    }

    function setTool(tool) {
        if (!root.tools[models[currentModelId]?.api_format] || !(tool in root.tools[models[currentModelId]?.api_format])) {
            root.addMessage(qsTr("Invalid tool. Supported tools:\n- %1").arg(root.availableTools.join("\n- ")), root.interfaceRole);
            return false;
        }
        GlobalConfig.ai.tool = tool;
        return true;
    }
    
    function getTemperature() {
        return root.temperature;
    }

    function setTemperature(value) {
        if (value == NaN || value < 0 || value > 2) {
            root.addMessage(qsTr("Temperature must be between 0 and 2"), Ai.interfaceRole);
            return;
        }
        GlobalConfig.ai.temperature = value;
        root.temperature = value;
        root.addMessage(qsTr("Temperature set to %1").arg(value), Ai.interfaceRole);
    }

    function setApiKey(key) {
        const model = models[currentModelId];
        if (!model.requires_key) {
            root.addMessage(qsTr("%1 does not require an API key").arg(model.name), Ai.interfaceRole);
            return;
        }
        if (!key || key.length === 0) {
            const model = models[currentModelId];
            root.addApiKeyAdvice(model)
            return;
        }
        KeyringStorage.setNestedField(["apiKeys", model.key_id], key.trim());
        root.addMessage(qsTr("API key set for %1").arg(model.name), Ai.interfaceRole);
    }

    function printApiKey() {
        const model = models[currentModelId];
        if (model.requires_key) {
            const key = root.apiKeys[model.key_id];
            if (key) {
                root.addMessage(qsTr("API key:\n\n```txt\n%1\n```").arg(key), Ai.interfaceRole);
            } else {
                root.addMessage(qsTr("No API key set for %1").arg(model.name), Ai.interfaceRole);
            }
        } else {
            root.addMessage(qsTr("%1 does not require an API key").arg(model.name), Ai.interfaceRole);
        }
    }

    function printTemperature() {
        root.addMessage(qsTr("Temperature: %1").arg(root.temperature), Ai.interfaceRole);
    }

    function clearMessages() {
        root.awaiting = false;
        root.messageIDs = [];
        root.messageByID = ({});
        root.tokenCount.input = -1;
        root.tokenCount.output = -1;
        root.tokenCount.total = -1;
        root.sessionCost = 0;
    }

    FileView {
        id: requesterScriptFile
    }

    Process {
        id: requester
        property list<string> baseCommand: ["bash"]
        property AiMessageData message
        property ApiStrategy currentStrategy
        property bool aborted: false
        property bool gotUsage: false
        property bool streaming: false
        property bool queued: false

        function markDone() {
            if (requester.message.done) return;
            const retrying = root.isQuotaError(requester.message.content) && root.currentTool === "search" && root.searchUnavailableFor !== requester.message.model;
            if (requester.gotUsage && root.price && root.tokenCount.input >= 0)
                root.sessionCost += (root.tokenCount.input * root.price.input + Math.max(0, root.tokenCount.output) * root.price.output) / 1e6;
            requester.message.doneAt = Date.now();
            requester.message.done = true;
            root.messageUpdated(requester.message.id);
            if (root.postResponseHook) {
                root.postResponseHook();
                root.postResponseHook = null; // Reset hook after use
            }
            root.saveChat("lastSession")
            if (!retrying) root.responseFinished()
        }

        function makeRequest() {
            // A tool reply can arrive mid-stream; wait for the running request to exit first.
            if (requester.streaming && requester.running) {
                requester.queued = true;
                return;
            }
            requester.queued = false;
            requester.streaming = true;
            const model = models[currentModelId];
            requester.aborted = false;
            requester.gotUsage = false;
            requester.currentStrategy = root.currentApiStrategy;
            requester.currentStrategy.reset(); // Reset strategy state

            /* Put API key in environment variable */
            if (model.requires_key) requester.environment[`${root.apiKeyEnvVarName}`] = root.apiKeys ? (root.apiKeys[model.key_id] ?? "") : ""

            /* Build endpoint, request data */
            const endpoint = root.currentApiStrategy.buildEndpoint(model);
            const messageArray = root.messageIDs.map(id => root.messageByID[id]);
            const filteredMessageArray = messageArray.filter(message => message.role !== Ai.interfaceRole);
            const data = root.currentApiStrategy.buildRequestData(model, filteredMessageArray, root.systemPrompt, root.temperature, (root.currentTool === "search" && root.searchUnavailableFor === root.currentModelId) ? [] : root.tools[model.api_format][root.currentTool], root.pendingFilePath);
            // console.log("[Ai] Request data: ", JSON.stringify(data, null, 2));

            let requestHeaders = {
                "Content-Type": "application/json",
            }
            
            /* Create local message object */
            const id = idForMessage(null);
            requester.message = root.aiMessageComponent.createObject(root, {
                "id": id,
                "role": "assistant",
                "model": currentModelId,
                "content": "",
                "rawContent": "",
                "thinking": true,
                "done": false,
                "startedAt": Date.now(),
            });
            root.messageIDs = [...root.messageIDs, id];
            root.messageByID[id] = requester.message;
            root.messagesChanged();

            /* Build header string for curl */ 
            let headerString = Object.entries(requestHeaders)
                .filter(([k, v]) => v && v.length > 0)
                .map(([k, v]) => `-H '${k}: ${v}'`)
                .join(' ');

            // console.log("Request headers: ", JSON.stringify(requestHeaders));
            // console.log("Header string: ", headerString);

            /* Get authorization header from strategy */
            const authHeader = requester.currentStrategy.buildAuthorizationHeader(root.apiKeyEnvVarName);
            
            /* Script shebang */
            const scriptShebang = "#!/usr/bin/env bash\n";

            /* Create extra setup when there's an attached file */
            let scriptFileSetupContent = ""
            if (root.pendingFilePath && root.pendingFilePath.length > 0) {
                requester.message.localFilePath = root.pendingFilePath;
                scriptFileSetupContent = requester.currentStrategy.buildScriptFileSetup(root.pendingFilePath);
                root.pendingFilePath = ""
            }

            /* Create command string */
            let scriptRequestContent = ""
            scriptRequestContent += requester.currentStrategy.buildCliCommand ? requester.currentStrategy.buildCliCommand(model, data) : `curl --no-buffer "${endpoint}"`
                + ` ${headerString}`
                + (authHeader ? ` ${authHeader}` : "")
                + ` --data '${root.shellSingleQuoteEscape(JSON.stringify(data))}'`
                + "\n"
            
            /* Send the request */
            const scriptContent = requester.currentStrategy.finalizeScriptContent(scriptShebang + scriptFileSetupContent + scriptRequestContent)
            const shellScriptPath = root.trimFileProtocol(root.requestScriptFilePath)
            requesterScriptFile.path = Qt.resolvedUrl(shellScriptPath)
            requesterScriptFile.setText(scriptContent)
            requester.command = baseCommand.concat([shellScriptPath]);
            requester.running = true
        }

        stdout: SplitParser {
            onRead: data => {
                if (data.length === 0) return;
                if (requester.message.thinking) requester.message.thinking = false;
                // console.log("[Ai] Raw response line: ", data);

                // Handle response line
                try {
                    const result = requester.currentStrategy.parseResponseLine(data, requester.message);
                    // console.log("[Ai] Parsed response result: ", JSON.stringify(result, null, 2));

                    if (result.functionCall) {
                        requester.message.functionCall = result.functionCall;
                        root.handleFunctionCall(result.functionCall.name, result.functionCall.args, requester.message);
                    }
                    if (result.tokenUsage) {
                        requester.gotUsage = true;
                        root.tokenCount.input = result.tokenUsage.input;
                        root.tokenCount.output = result.tokenUsage.output;
                        root.tokenCount.total = result.tokenUsage.total;
                    }
                    if (result.finished) {
                        requester.markDone();
                    }
                    
                } catch (e) {
                    console.log("[AI] Could not parse response: ", e);
                    requester.message.rawContent += data;
                    requester.message.content += data;
                }
                root.messageUpdated(requester.message.id);
            }
        }

        onExited: (exitCode, exitStatus) => {
            requester.streaming = false;
            const result = requester.currentStrategy.onRequestFinished(requester.message);

            const failed = requester.message;
            if (!requester.aborted && root.isQuotaError(failed.content) && root.currentTool === "search" && root.searchUnavailableFor !== failed.model) {
                root.searchUnavailableFor = failed.model;
                searchRecovery.restart();
                root.pendingFilePath = failed.localFilePath ?? "";
                requester.queued = false;
                delete root.messageByID[failed.id];
                root.messageIDs = root.messageIDs.filter(id => id !== failed.id);
                requester.makeRequest();
                return;
            }

            if (result.finished) {
                requester.markDone();
            } else if (!requester.message.done) {
                requester.markDone();
            }

            if (!requester.aborted && !requester.queued && (exitCode !== 0 || requester.message.content.trim() === ""))
                root.failed();

            // Handle error responses
            if (requester.message.content.includes("API key not valid") || requester.message.content.includes("invalid x-api-key")) {
                root.addApiKeyAdvice(models[requester.message.model]);
            }

            if (requester.queued && !requester.aborted)
                requester.makeRequest();
            requester.queued = false;
        }
    }

    function sendUserMessage(message) {
        if (message.length === 0) return;
        root.addMessage(message, "user");
        requester.makeRequest();
    }

    function lastUserIndex() {
        for (let i = root.messageIDs.length - 1; i >= 0; i--)
            { const m = root.messageByID[root.messageIDs[i]]; if (m?.role === "user" && !m.functionName) return i; }
        return -1;
    }

    function dropFrom(index) {
        if (index < 0) return; // removeMessage ignores a negative index, so the loop below would never end
        root.awaiting = false;
        while (root.messageIDs.length > index) root.removeMessage(root.messageIDs.length - 1);
        root.messagesChanged();
        root.saveChat("lastSession");
    }

    function stop() {
        if (requester.running) { requester.aborted = true; requester.running = false; }
        if (commandExecutionProc.running) { commandExecutionProc.aborted = true; commandExecutionProc.running = false; }
        if (fileSearchProc.running) { fileSearchProc.aborted = true; fileSearchProc.running = false; }
        if (root.awaiting) {
            for (const id of root.messageIDs) {
                const m = root.messageByID[id];
                if (m?.functionPending) {
                    m.functionPending = false;
                    root.messageUpdated(m.id);
                    root.addFunctionOutputMessage(m.functionName, qsTr("Cancelled by user"));
                }
            }
        }
        root.awaiting = false;
    }

    readonly property var commands: [
        {name: "clear", hint: "", desc: "clear chat history"},
        {name: "stop", hint: "", desc: "stop the current reply"},
        {name: "attach", hint: "[path]", desc: "attach a file or image to your next message"},
        {name: "paste", hint: "", desc: "attach the image in your clipboard"},
        {name: "volume", hint: "[0-100]", desc: "set the volume"},
        {name: "brightness", hint: "[0-100]", desc: "set the screen brightness"},
        {name: "open", hint: "[app]", desc: "launch an app"},
        {name: "wifi", hint: "[on|off]", desc: "turn Wi-Fi on or off"},
        {name: "routine", hint: "[name | add name step; step | rm name]", desc: "run or edit routines (a routine is a list of commands, run it with /name)"},
        {name: "remember", hint: "[fact]", desc: "teach Coco a fact about you (kept across chats)"},
        {name: "forget", hint: "[number | all]", desc: "forget a remembered fact"},
        {name: "memory", hint: "", desc: "list what Coco remembers"},
        {name: "briefing", hint: "", desc: "summary of today: events, tasks, habits and weather"},
        {name: "search", hint: "[text]", desc: "search your saved chats"},
        {name: "price", hint: "[input output]", desc: "set the price per 1M tokens for the current model, for the cost readout"},
        {name: "persona", hint: "[name]", desc: "switch personality (coder, tutor, brief, translator, editor, off)"},
        {name: "retry", hint: "", desc: "regenerate the last reply"},
        {name: "undo", hint: "", desc: "remove the last exchange"},
        {name: "summary", hint: "", desc: "summarize the chat so far"},
        {name: "model", hint: "[id]", desc: "show or switch model"},
        {name: "temp", hint: "[0-2]", desc: "show or set temperature"},
        {name: "tool", hint: "[name]", desc: "show or switch tool"},
        {name: "key", hint: "[key]", desc: "set API key for the current model"},
        {name: "prompt", hint: "", desc: "show system prompt"},
        {name: "system", hint: "[text]", desc: "override system prompt for this session (empty resets)"},
        {name: "tokens", hint: "", desc: "show token usage"},
        {name: "copy", hint: "", desc: "copy the last reply"},
        {name: "window", hint: "", desc: "attach the focused window to your next message"},
        {name: "screenshot", hint: "", desc: "attach a screenshot to your next message"},
        {name: "region", hint: "[question]", desc: "drag a box on screen and attach it; with a question it is sent straight away"},
        {name: "translate", hint: "[language]", desc: "drag a box on screen and translate the text in it"},
        {name: "todo", hint: "[text]", desc: "add a todo"},
        {name: "pomodoro", hint: "", desc: "start or pause the focus timer"},
        {name: "agents", hint: "[log]", desc: "show what your coding agents are doing (log: recent activity)"},
        {name: "focus-mode", hint: "[on|off]", desc: "quiet Coco, hold agent approvals and silence notifications"},
        {name: "screen", hint: "[here|name]", desc: "move desktop Coco to another monitor (no argument: the next one)"},
        {name: "save", hint: "[name]", desc: "save this chat"},
        {name: "load", hint: "[name]", desc: "load a saved chat"},
        {name: "rename", hint: "[old] [new]", desc: "rename a saved chat"},
        {name: "delete", hint: "[name]", desc: "delete a saved chat"},
        {name: "chats", hint: "", desc: "list saved chats"},
        {name: "export", hint: "", desc: "export this chat to a markdown file in your home folder"},
        {name: "help", hint: "", desc: "list commands"}
    ]

    function autoName() {
        const m = root.messageIDs.map(id => root.messageByID[id]).find(x => x.role === "user");
        return (m?.rawContent ?? "").replace(/[^\w ]/g, "").trim().slice(0, 28).replace(/\s+/g, "-") || "chat";
    }

    property int routineDepth: 0
    property var routines: ({"focus": ["/volume 15", "/pomodoro"]})

    FileView {
        id: routineFile

        printErrors: false
        path: `${Paths.data}/coco-routines.json`
        onLoaded: {
            try {
                root.routines = Object.assign({}, root.routines, JSON.parse(text()));
            } catch (e) {
                console.log("[AI] Could not read routines: ", e);
            }
        }
    }

    FileView {
        id: memoryFile

        printErrors: false
        path: `${Paths.data}/coco-memory.json`
        onLoaded: {
            try {
                root.memory = JSON.parse(text());
            } catch (e) {
                console.log("[AI] Could not read memory: ", e);
            }
        }
    }

    FileView {
        id: priceFile

        printErrors: false
        path: `${Paths.data}/coco-prices.json`
        onLoaded: {
            try {
                root.prices = JSON.parse(text());
            } catch (e) {
                console.log("[AI] Could not read prices: ", e);
            }
        }
    }

    function remember(fact: string): string {
        const f = fact.trim();
        if (!f)
            return qsTr("Nothing to remember");
        if (!root.memory.includes(f)) {
            root.memory = [...root.memory, f];
            memoryFile.setText(JSON.stringify(root.memory));
        }
        return qsTr("Remembered: %1").arg(f);
    }

    function briefingPrompt(): string {
        const today = Habits.isoDate(new Date());
        const todos = Todos.items.filter(i => !i.done).map(i => `- ${i.text}${i.dueDate ? " (due " + i.dueDate + " " + i.dueTime + ")" : ""}`);
        const habits = Habits.habits.filter(h => !Habits.isDone(h.id, today)).map(h => `- ${h.text}`);
        const events = GCalendar.upcoming.map(e => `- ${GCalendar.formatEventTime(e)} ${e.summary}`);
        return `Give me a short, friendly briefing for today (${DateTimeInfo.collapsedCalendarFormat}). Two or three lines, then a suggestion for what to start with.\n\nWeather: ${Weather.description}, ${Weather.temp}\nEvents:\n${events.join("\n") || "none"}\nOpen tasks:\n${todos.join("\n") || "none"}\nHabits not done yet:\n${habits.join("\n") || "none"}`;
    }

    function searchChats(q: string): void {
        const t = q.trim();
        if (!t) {
            root.searchHits = [];
            return;
        }
        searchProc.query = t;
        searchProc.running = false;
        searchProc.running = true;
    }

    Process {
        id: searchProc

        property string query: ""

        command: ["grep", "-rliF", "--include=*.json", "--", query, Paths.aiChats]
        stdout: StdioCollector {
            onStreamFinished: root.searchHits = text.split("\n").filter(l => l.length)
        }
    }

    Process {
        id: pasteProc

        property string file: ""

        command: ["sh", "-c", "wl-paste -t image/png > \"$1\" && [ -s \"$1\" ]", "_", file]
        onExited: code => {
            if (code === 0) {
                root.attachFile(file);
                root.addMessage(qsTr("Image attached — send your question"), root.interfaceRole);
            } else root.addMessage(qsTr("No image in the clipboard"), root.interfaceRole);
        }
    }

    function chatName(path) {
        return path.split("/").pop().replace(/\.json$/, "");
    }

    FileView {
        id: exportFile
    }

    Process {
        id: screenshotProc
        property string file: ""
        property string geometry: ""
        property string autoPrompt: ""
        command: geometry ? ["grim", "-g", geometry, file] : ["grim", file]
        onExited: code => {
            const ask = autoPrompt;
            autoPrompt = "";
            if (code !== 0) return root.addMessage(qsTr("Screenshot failed (is grim installed?)"), root.interfaceRole);
            root.attachFile(file);
            if (ask) root.sendUserMessage(ask);
            else root.addMessage(qsTr("Screenshot attached — send your question"), root.interfaceRole);
        }
    }

    Process {
        id: regionProc

        property string prompt: ""
        command: ["slurp"]
        stdout: StdioCollector {
            onStreamFinished: {
                const g = text.trim();
                if (!g) return root.addMessage(qsTr("Region selection cancelled (is slurp installed?)"), root.interfaceRole);
                screenshotProc.geometry = g;
                screenshotProc.autoPrompt = regionProc.prompt;
                screenshotProc.file = `/tmp/coco-shot-${Date.now()}.png`;
                screenshotProc.running = true;
            }
        }
    }

    // Returns true if text was a slash command (and was handled).
    function runCommand(text) {
        if (!text.startsWith("/")) return false;
        const [cmd, ...rest] = text.slice(1).trim().split(/\s+/);
        const arg = rest.join(" ");
        const say = msg => root.addMessage(msg, root.interfaceRole);

        switch (cmd.toLowerCase()) {
        case "clear":
        case "new":
            root.clearMessages();
            root.saveChat("lastSession");
            break;
        case "stop":
            root.stop();
            break;
        case "remember":
            say(root.remember(arg));
            break;
        case "memory":
            say(root.memory.length ? qsTr("I remember:\n%1").arg(root.memory.map((m, i) => `${i + 1}. ${m}`).join("\n")) : qsTr("I don't remember anything yet. Try /remember [fact]"));
            break;
        case "forget": {
            if (arg === "all")
                root.memory = [];
            else if (/^\d+$/.test(arg) && root.memory[Number(arg) - 1] !== undefined)
                root.memory = root.memory.filter((m, i) => i !== Number(arg) - 1);
            else return say(qsTr("Usage: /forget [number | all] (see /memory)")), true;
            memoryFile.setText(JSON.stringify(root.memory));
            say(qsTr("Forgotten"));
            break;
        }
        case "briefing":
            root.sendUserMessage(root.briefingPrompt());
            break;
        case "search":
            if (!arg) return say(qsTr("Usage: /search [text]")), true;
            root.searchChats(arg);
            say(qsTr("Searching your chats for \"%1\"; open the history panel to see the matches").arg(arg));
            break;
        case "price": {
            const [pin, pout] = rest.map(Number);
            if (!(pin >= 0) || !(pout >= 0) || rest.length < 2)
                return say(root.price ? qsTr("Price for %1: $%2 in, $%3 out per 1M tokens. Change it with /price [input] [output]").arg(root.currentModelId).arg(root.price.input).arg(root.price.output) : qsTr("Usage: /price [input] [output], dollars per 1M tokens for the current model")), true;
            root.prices = Object.assign({}, root.prices, {[root.currentModelId]: {input: pin, output: pout}});
            priceFile.setText(JSON.stringify(root.prices));
            say(qsTr("Price saved for %1").arg(root.currentModelId));
            break;
        }
        case "persona":
            if (!arg) say(qsTr("Persona: %1\n\nAvailable: %2, off").arg(root.persona || "default").arg(Object.keys(root.personas).join(", ")));
            else if (arg === "off" || arg === "default") {
                root.persona = "";
                say(qsTr("Persona reset"));
            } else if (Object.prototype.hasOwnProperty.call(root.personas, arg)) {
                root.persona = arg;
                say(qsTr("Persona set to %1").arg(arg));
            } else say(qsTr("Unknown persona. Available: %1, off").arg(Object.keys(root.personas).join(", ")));
            break;
        case "retry": {
            const i = root.lastUserIndex();
            if (i < 0) return say(qsTr("Nothing to retry")), true;
            const file = root.messageIDs.slice(i + 1).map(id => root.messageByID[id]?.localFilePath).find(f => f);
            root.dropFrom(i + 1);
            if (file)
                root.pendingFilePath = file;
            requester.makeRequest();
            break;
        }
        case "undo": {
            const i = root.lastUserIndex();
            if (i < 0) return say(qsTr("Nothing to undo")), true;
            root.dropFrom(i);
            break;
        }
        case "summary":
            root.sendUserMessage("Summarize our conversation so far in a few short bullet points.");
            break;
        case "model":
            if (arg) root.setModel(arg);
            else say(qsTr("Current model: %1\n\nAvailable: %2").arg(root.currentModelId).arg(root.modelList.join(", ")));
            break;
        case "temp":
            if (arg) root.setTemperature(parseFloat(arg));
            else root.printTemperature();
            break;
        case "tool":
            if (arg) {
                if (root.setTool(arg)) say(qsTr("Tool set to %1").arg(arg));
            } else say(qsTr("Current tool: %1\n\nAvailable: %2").arg(root.currentTool).arg(root.availableTools.join(", ")));
            break;
        case "key":
            if (arg) root.setApiKey(arg);
            else say(qsTr("Usage: /key [api key] (sets the key for the current model)"));
            break;
        case "prompt":
            root.printPrompt();
            break;
        case "system":
            root.promptOverride = arg;
            say(arg ? qsTr("System prompt overridden for this session") : qsTr("System prompt reset"));
            break;
        case "tokens":
            say(root.tokenCount.total < 0 ? qsTr("No token usage yet") : qsTr("Tokens — input: %1, output: %2, total: %3").arg(root.tokenCount.input).arg(root.tokenCount.output).arg(root.tokenCount.total) + (root.price ? qsTr("\nCost this chat: ~$%1").arg(root.sessionCost.toFixed(4)) : qsTr("\nSet a price with /price [input] [output] to see the cost")));
            break;
        case "copy": {
            const last = root.messageIDs.map(id => root.messageByID[id]).reverse().find(m => m.role === "assistant");
            if (!last) return say(qsTr("Nothing to copy")), true;
            Quickshell.clipboardText = last.rawContent;
            say(qsTr("Copied last reply to clipboard"));
            break;
        }
        case "window": {
            const w = Hypr.activeToplevel?.lastIpcObject;
            if (!w?.size?.[0]) {
                say(qsTr("No focused window to attach"));
                break;
            }
            screenshotProc.geometry = `${w.at[0]},${w.at[1]} ${w.size[0]}x${w.size[1]}`;
            screenshotProc.file = `/tmp/coco-shot-${Date.now()}.png`;
            screenshotProc.running = true;
            break;
        }
        case "region":
        case "translate":
            regionProc.prompt = cmd.toLowerCase() === "translate" ? `Translate the text in this image to ${arg || "English"}. Reply with just the translation.` : arg;
            regionProc.running = true;
            break;
        case "screenshot":
            screenshotProc.geometry = "";
            screenshotProc.file = `/tmp/coco-shot-${Date.now()}.png`;
            screenshotProc.running = true;
            break;
        case "todo":
            if (arg) {
                Todos.add(arg, "", "", "none");
                say(qsTr("Added todo: %1").arg(arg));
            } else say(qsTr("Usage: /todo [text]"));
            break;
        case "agents":
            if (arg === "log") {
                const h = AgentSessions.history.slice(0, 15);
                say(h.length ? h.map(e => `${Qt.formatTime(new Date(e.ts), "HH:mm")}  ${e.project || e.agent}: ${e.text}`).join("\n") : qsTr("No agent activity recorded yet"));
            } else say(localTools.call("get_agent_sessions", {}));
            break;
        case "pomodoro":
            Pomodoro.toggle();
            say(Pomodoro.running ? qsTr("Pomodoro started — %1 left").arg(Pomodoro.label) : qsTr("Pomodoro paused — %1 left").arg(Pomodoro.label));
            break;
        case "focus-mode":
            Bit.setFocusMode(arg === "on" ? true : arg === "off" ? false : !Bit.focusMode);
            say(Bit.focusMode ? qsTr("Focus mode on: Coco is quiet, agent approvals wait in the dashboard, notifications are silenced") : qsTr("Focus mode off"));
            break;
        case "screen": {
            const names = Screens.screens.map(x => x.name);
            if (names.length < 2) return say(qsTr("You only have one screen")), true;
            const a = arg.toLowerCase();
            const target = !a || a === "next" ? "" : a === "here" ? (Hypr.focusedMonitor?.name ?? "") : arg;
            if (!target)
                Bit.nextScreen(Bit.spotY);
            else if (names.includes(target))
                Bit.toScreen(target, -1);
            else
                return say(qsTr("No screen called %1 — you have %2").arg(arg).arg(names.join(", "))), true;
            say(qsTr("Coco is on %1").arg(Bit.homeScreen));
            break;
        }
        case "save":
        {
            const n = arg || root.autoName();
            root.saveChat(n);
            say(qsTr("Saved chat as %1").arg(n));
            break;
        }
        case "attach":
            if (!arg) return say(qsTr("Usage: /attach [path] (or drop a file on the chat)")), true;
            root.attachFile(arg);
            say(qsTr("Attached %1 — send your question").arg(arg));
            break;
        case "paste":
            pasteProc.file = `/tmp/coco-paste-${Date.now()}.png`;
            pasteProc.running = true;
            break;
        case "volume":
        case "brightness":
            if (!arg || isNaN(parseFloat(arg))) return say(qsTr("Usage: /%1 [0-100]").arg(cmd)), true;
            say(localTools.call(cmd === "volume" ? "set_volume" : "set_brightness", {percent: parseFloat(arg)}));
            break;
        case "open":
            if (!arg) return say(qsTr("Usage: /open [app]")), true;
            say(localTools.call("open_app", {name: arg}));
            break;
        case "wifi":
            if (arg !== "on" && arg !== "off") return say(qsTr("Usage: /wifi [on|off]")), true;
            say(localTools.call("set_wifi", {enabled: arg === "on"}));
            break;
        case "routine": {
            const [sub, name] = rest;
            if (!sub) say(qsTr("Routines:\n%1").arg(Object.keys(root.routines).map(n => `- /${n} — ${root.routines[n].join("; ")}`).join("\n")));
            else if (sub === "add" && name) {
                const steps = rest.slice(2).join(" ").split(";").map(x => x.trim()).filter(x => x.length);
                if (!steps.length) return say(qsTr("Usage: /routine add [name] [step; step]")), true;
                if (root.commands.some(c => c.name === name)) return say(qsTr("/%1 is a built-in command, pick another name").arg(name)), true;
                root.routines = Object.assign({}, root.routines, {[name]: steps});
                routineFile.setText(JSON.stringify(root.routines));
                say(qsTr("Saved routine %1").arg(name));
            } else if (sub === "rm" && name) {
                const r = Object.assign({}, root.routines);
                delete r[name];
                root.routines = r;
                routineFile.setText(JSON.stringify(r));
                say(qsTr("Removed routine %1").arg(name));
            } else return root.runCommand(`/${sub}`);
            break;
        }
        case "load":
            if (arg) root.loadChat(arg);
            else say(qsTr("Usage: /load [name]"));
            break;
        case "rename": {
            const [from, to] = rest;
            if (!from || !to) return say(qsTr("Usage: /rename [old] [new]")), true;
            Quickshell.execDetached(["mv", `${Paths.aiChats}/${from}.json`, `${Paths.aiChats}/${to}.json`]);
            root.savedChats = root.savedChats.map(c => root.chatName(c) === from ? `${Paths.aiChats}/${to}.json` : c);
            say(qsTr("Renamed %1 to %2").arg(from).arg(to));
            break;
        }
        case "delete":
            if (!arg) return say(qsTr("Usage: /delete [name]")), true;
            Quickshell.execDetached(["rm", "-f", `${Paths.aiChats}/${arg}.json`]);
            root.savedChats = root.savedChats.filter(c => root.chatName(c) !== arg);
            say(qsTr("Deleted %1").arg(arg));
            break;
        case "chats":
            say(root.savedChats.length ? qsTr("Saved chats:\n- %1").arg(root.savedChats.map(root.chatName).join("\n- ")) : qsTr("No saved chats"));
            break;
        case "export": {
            const md = root.messageIDs.map(id => root.messageByID[id]).filter(m => m.role === "user" || m.role === "assistant")
                .map(m => `**${m.role === "user" ? "You" : "Coco"}:** ${m.rawContent}`).join("\n\n");
            exportFile.path = `${Paths.home}/coco-chat-${Date.now()}.md`;
            exportFile.setText(md);
            say(qsTr("Exported to %1").arg(exportFile.path));
            break;
        }
        case "help":
            say(qsTr("Commands:\n%1").arg(root.commands.map(c => `- /${c.name} ${c.hint} — ${c.desc}`).join("\n")));
            break;
        default:
            if (Object.prototype.hasOwnProperty.call(root.routines, cmd)) {
                if (root.routineDepth >= 3) return say(qsTr("Routine /%1 nests too deep, stopped").arg(cmd)), true;
                root.routineDepth++;
                try {
                    root.routines[cmd].filter(x => !/^\/routine\b/.test(x)).forEach(x => root.runCommand(x) || root.sendUserMessage(x));
                } finally {
                    root.routineDepth--;
                }
            } else say(qsTr("Unknown command /%1. Try /help").arg(cmd));
        }
        return true;
    }

    function attachFile(filePath: string) {
        root.pendingFilePath = root.trimFileProtocol(filePath);
    }

    function createFunctionOutputMessage(name, output, includeOutputInChat = true) {
        const id = idForMessage(null);
        return aiMessageComponent.createObject(root, {
            "id": id,
            "role": "user",
            "content": `[[ Output of ${name} ]]${includeOutputInChat ? ("\n\n<think>\n" + output + "\n</think>") : ""}`,
            "rawContent": `[[ Output of ${name} ]]${includeOutputInChat ? ("\n\n<think>\n" + output + "\n</think>") : ""}`,
            "functionName": name,
            "functionResponse": output,
            "thinking": false,
            "done": true,
            // "visibleToUser": false,
        });
    }

    function addFunctionOutputMessage(name, output) {
        const aiMessage = createFunctionOutputMessage(name, output);
        root.messageIDs = [...root.messageIDs, aiMessage.id];
        root.messageByID[aiMessage.id] = aiMessage;
        root.messagesChanged();
    }

    function rejectCommand(message: AiMessageData) {
        if (!message.functionPending) return;
        message.functionPending = false; // User decided, no more "thinking"
        root.awaiting = false;
        root.messageUpdated(message.id);
        addFunctionOutputMessage(message.functionName, qsTr("Command rejected by user"))
        requester.makeRequest();
    }

    function approveCommand(message: AiMessageData) {
        if (!message.functionPending) return;
        message.functionPending = false; // User decided, no more "thinking"
        root.awaiting = false;
        root.messageUpdated(message.id);

        if (message.functionName in localTools.defs) {
            root.runLocalTool(message.functionName, message.functionCall.args);
            return;
        }

        const responseMessage = createFunctionOutputMessage(message.functionName, "", false);
        root.messageIDs = [...root.messageIDs, responseMessage.id];
        root.messageByID[responseMessage.id] = responseMessage;
        root.messagesChanged();

        commandExecutionProc.message = responseMessage;
        commandExecutionProc.baseMessageContent = responseMessage.content;
        commandExecutionProc.shellCommand = message.functionCall.args.command;
        commandExecutionProc.aborted = false;
        commandExecutionProc.running = true; // Start the command execution
    }

    Process {
        id: commandExecutionProc
        property string shellCommand: ""
        property AiMessageData message
        property string baseMessageContent: ""
        property bool aborted: false
        command: ["bash", "-c", shellCommand]
        stdout: SplitParser {
            onRead: (output) => {
                commandExecutionProc.message.functionResponse += output + "\n\n";
                const updatedContent = commandExecutionProc.baseMessageContent + `\n\n<think>\n<tt>${commandExecutionProc.message.functionResponse}</tt>\n</think>`;
                commandExecutionProc.message.rawContent = updatedContent;
                commandExecutionProc.message.content = updatedContent;
                root.messageUpdated(commandExecutionProc.message.id);
            }
        }
        onExited: (exitCode, exitStatus) => {
            commandExecutionProc.message.functionResponse += `[[ Command exited with code ${exitCode} (${exitStatus}) ]]\n`;
            if (commandExecutionProc.aborted) return;
            requester.makeRequest(); // Continue
        }
    }

    Process {
        id: fileSearchProc
        property string toolName: ""
        property bool aborted: false
        stdout: StdioCollector {
            id: fileSearchOut
        }
        onExited: {
            fileSearchTimeout.stop();
            root.addFunctionOutputMessage(toolName, fileSearchOut.text.trim() || qsTr("No matches"));
            if (fileSearchProc.aborted) return;
            requester.makeRequest();
        }
    }

    Timer {
        id: fileSearchTimeout
        interval: 15000
        onTriggered: fileSearchProc.running = false // killed process still exits, so onExited reports what it found
    }

    function runLocalTool(name, args: var) {
        if (localTools.defs[name].argv) {
            fileSearchProc.running = false;
            fileSearchProc.aborted = false;
            fileSearchProc.toolName = name;
            fileSearchProc.command = ["sh", "-c", "\"$@\" 2>/dev/null | head -n 50", "_", ...localTools.defs[name].argv(args)];
            fileSearchProc.running = true;
            fileSearchTimeout.restart();
        } else {
            addFunctionOutputMessage(name, localTools.call(name, args));
            requester.makeRequest();
        }
    }

    function handleFunctionCall(name, args: var, message: AiMessageData) {
        if (name === "switch_to_search_mode") {
            const modelId = root.currentModelId;
            root.currentTool = "search"
            root.postResponseHook = () => { root.currentTool = "functions" }
            addFunctionOutputMessage(name, qsTr("Switched to search mode. Continue with the user's request."))
            requester.makeRequest();
        } else if (name === "get_shell_config") {
            const configJson = root.toPlainObject(GlobalConfig.ai)
            addFunctionOutputMessage(name, JSON.stringify(configJson));
            requester.makeRequest();
        } else if (name === "set_shell_config") {
            if (!args.key || !args.value) {
                addFunctionOutputMessage(name, qsTr("Invalid arguments. Must provide `key` and `value`."));
                return;
            }
            const key = args.key;
            const value = args.value;
            Config.setNestedValue(key, value);
        } else if (name === "run_shell_command") {
            if (!args.command || args.command.length === 0) {
                addFunctionOutputMessage(name, qsTr("Invalid arguments. Must provide `command`."));
                return;
            }
            const contentToAppend = `\n\n**Command execution request**\n\n\`\`\`command\n${args.command}\n\`\`\``;
            message.rawContent += contentToAppend;
            message.content += contentToAppend;
            message.functionPending = true; // Use thinking to indicate the command is waiting for approval
            root.awaiting = true;
            root.messageUpdated(message.id);
        }
        else if (name in localTools.defs) {
            if (localTools.defs[name].confirm) {
                const ask = `\n\n**Action request**\n\n\`\`\`action\n${name}(${JSON.stringify(args)})\n\`\`\``;
                message.rawContent += ask;
                message.content += ask;
                message.functionPending = true;
                root.awaiting = true;
                root.messageUpdated(message.id);
            } else {
                root.runLocalTool(name, args);
            }
        }
        else root.addMessage(qsTr("Unknown function call: %1").arg(name), "assistant");
    }

    function chatToJson() {
        return root.messageIDs.map(id => {
            const message = root.messageByID[id]
            return ({
                "role": message.role,
                "rawContent": message.rawContent,
                "fileMimeType": message.fileMimeType,
                "fileUri": message.fileUri,
                "localFilePath": message.localFilePath,
                "model": message.model,
                "thinking": false,
                "done": true,
                "annotations": message.annotations,
                "annotationSources": message.annotationSources,
                "functionName": message.functionName,
                "functionCall": message.functionCall,
                "functionResponse": message.functionResponse,
                "functionPending": message.functionPending,
                "visibleToUser": message.visibleToUser,
            })
        })
    }

    FileView {
        id: chatSaveFile
        property string chatName: ""
        path: chatName.length > 0 ? `${Paths.aiChats}/${chatName}.json` : ""
        blockLoading: true // Prevent race conditions
    }

    /**
     * Saves chat to a JSON list of message objects.
     * @param chatName name of the chat
     */
    function saveChat(chatName) {
        chatSaveFile.chatName = chatName.trim()
        const saveContent = JSON.stringify(root.chatToJson())
        chatSaveFile.setText(saveContent)
        getSavedChats.running = true;
    }

    /**
     * Loads chat from a JSON list of message objects.
     * @param chatName name of the chat
     */
    function loadChat(chatName) {
        try {
            chatSaveFile.chatName = chatName.trim()
            chatSaveFile.reload()
            const saveContent = chatSaveFile.text()
            // console.log(saveContent)
            const saveData = JSON.parse(saveContent)
            root.clearMessages()
            root.messageIDs = saveData.map((_, i) => {
                return i
            })
            // console.log(JSON.stringify(messageIDs))
            for (let i = 0; i < saveData.length; i++) {
                const message = saveData[i];
                root.messageByID[i] = root.aiMessageComponent.createObject(root, {
                    "id": i.toString(),
                    "role": message.role,
                    "rawContent": message.rawContent,
                    "content": message.rawContent,
                    "fileMimeType": message.fileMimeType,
                    "fileUri": message.fileUri,
                    "localFilePath": message.localFilePath,
                    "model": message.model,
                    "thinking": message.thinking,
                    "done": message.done,
                    "annotations": message.annotations,
                    "annotationSources": message.annotationSources,
                    "functionName": message.functionName,
                    "functionCall": message.functionCall,
                    "functionResponse": message.functionResponse,
                    "functionPending": message.functionPending ?? false,
                    "visibleToUser": message.visibleToUser,
                });
                if (message.functionPending) root.awaiting = true;
            }
            root.messagesChanged();
        } catch (e) {
            console.log("[AI] Could not load chat: ", e);
        } finally {
            getSavedChats.running = true;
        }
    }
}
