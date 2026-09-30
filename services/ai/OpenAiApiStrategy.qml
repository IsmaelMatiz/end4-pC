import QtQuick

ApiStrategy {
    id: root
    property bool isReasoning: false
    // Tool calls arrive split across stream chunks (id and name first, then
    // the arguments string in pieces), keyed by index. They are assembled here
    // and handed over once the request has finished.
    property var pendingToolCalls: ({})
    
    function buildEndpoint(model: AiModel): string {
        // console.log("[AI] Endpoint: " + model.endpoint);
        return model.endpoint;
    }

    function buildRequestData(model: AiModel, messages, systemPrompt: string, temperature: real, tools: list<var>, filePath: string) {
        let baseData = {
            "model": model.model,
            "messages": [
                {role: "system", content: systemPrompt},
                ...root.toOpenAiMessages(messages),
            ],
            "stream": true,
            "tools": tools,
            "temperature": temperature,
        };
        return model.extraParams ? Object.assign({}, baseData, model.extraParams) : baseData;
    }

    // Assistant turns that called a function carry `tool_calls`, and the
    // function's output goes back as a `tool` message with the matching id.
    function toOpenAiMessages(messages) {
        let lastToolCallId = "";
        return messages.map(message => {
            const call = message.functionCall;
            if (message.role === "assistant" && call?.id) {
                lastToolCallId = call.id;
                return {
                    "role": "assistant",
                    "content": message.rawContent,
                    "tool_calls": [{
                        "id": call.id,
                        "type": "function",
                        "function": {
                            "name": call.name,
                            "arguments": JSON.stringify(call.args ?? {}),
                        },
                    }],
                };
            }
            if (message.functionName?.length > 0 && message.functionResponse !== undefined && lastToolCallId.length > 0) {
                const toolMessage = {
                    "role": "tool",
                    "tool_call_id": lastToolCallId,
                    "content": message.functionResponse,
                };
                lastToolCallId = "";
                return toolMessage;
            }
            return {
                "role": message.role,
                "content": message.rawContent,
            };
        });
    }

    function buildAuthorizationHeader(apiKeyEnvVarName: string): string {
        return `-H "Authorization: Bearer \$\{${apiKeyEnvVarName}\}"`;
    }

    function parseResponseLine(line, message) {
        // Remove 'data: ' prefix if present and trim whitespace
        let cleanData = line.trim();
        if (cleanData.startsWith("data:")) {
            cleanData = cleanData.slice(5).trim();
        }

        // console.log("[AI] OpenAI: Data:", cleanData);
        
        // Handle special cases
        if (!cleanData || cleanData.startsWith(":")) return {};
        if (cleanData === "[DONE]") {
            return { finished: true };
        }
        
        // Real stuff
        try {
            const dataJson = JSON.parse(cleanData);

            // Error response handling
            if (dataJson.error) {
                const errorMsg = `**Error**: ${dataJson.error.message || JSON.stringify(dataJson.error)}`;
                message.rawContent += errorMsg;
                message.content += errorMsg;
                return { finished: true };
            }

            let newContent = "";

            for (const toolCall of (dataJson.choices?.[0]?.delta?.tool_calls ?? [])) {
                const index = toolCall.index ?? 0;
                const pending = pendingToolCalls[index] ?? { id: "", name: "", arguments: "" };
                if (toolCall.id) pending.id = toolCall.id;
                if (toolCall.function?.name) pending.name += toolCall.function.name;
                if (toolCall.function?.arguments) pending.arguments += toolCall.function.arguments;
                pendingToolCalls[index] = pending;
            }

            const responseContent = dataJson.choices[0]?.delta?.content || dataJson.message?.content;
            const responseReasoning = dataJson.choices[0]?.delta?.reasoning || dataJson.choices[0]?.delta?.reasoning_content;

            if (responseContent && responseContent.length > 0) {
                if (isReasoning) {
                    isReasoning = false;
                    const endBlock = "\n\n</think>\n\n";
                    message.content += endBlock;
                    message.rawContent += endBlock;
                }
                newContent = responseContent;
            } else if (responseReasoning && responseReasoning.length > 0) {
                if (!isReasoning) {
                    isReasoning = true;
                    const startBlock = "\n\n<think>\n\n";
                    message.rawContent += startBlock;
                    message.content += startBlock;
                }
                newContent = responseReasoning;
            }

            message.content += newContent;
            message.rawContent += newContent;

            // Usage metadata
            if (dataJson.usage) {
                return {
                    tokenUsage: {
                        input: dataJson.usage.prompt_tokens ?? -1,
                        output: dataJson.usage.completion_tokens ?? -1,
                        total: dataJson.usage.total_tokens ?? -1
                    }
                };
            }

            if (dataJson.done) {
                return { finished: true };
            }
            
        } catch (e) {
            console.log("[AI] OpenAI: Could not parse line: ", e);
            message.rawContent += line;
            message.content += line;
        }
        
        return {};
    }
    
    function onRequestFinished(message) {
        // The UI handles one function call per turn, like the other formats.
        const call = pendingToolCalls[Object.keys(pendingToolCalls)[0]];
        pendingToolCalls = {};
        if (!call?.name) return {};

        let args = {};
        try {
            args = call.arguments.length > 0 ? JSON.parse(call.arguments) : {};
        } catch (e) {
            console.log("[AI] OpenAI: Could not parse tool call arguments: ", call.arguments);
        }
        message.functionName = call.name;
        return { functionCall: { name: call.name, args: args, id: call.id || `call_${Date.now()}` } };
    }
    
    function reset() {
        isReasoning = false;
        pendingToolCalls = {};
    }

}
