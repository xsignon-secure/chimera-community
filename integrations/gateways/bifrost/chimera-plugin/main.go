// Chimera for Bifrost (maximhq/bifrost): asks Chimera about every MCP tool call before Bifrost runs it.
//
//	allow         -> Bifrost runs the tool as usual
//	hold          -> the agent gets Chimera's "needs approval" message; the real tool does not run
//	deny          -> refused
//	decoy         -> the agent gets the decoy's believable answer; the real tool does not run
//	Chimera down  -> every tool call is refused
//
// It covers tools called through Bifrost's /mcp endpoint and tools Bifrost runs for a model in agent mode.
// Build it with build.sh, against the same Bifrost source as the Bifrost binary that loads it (Go plugins
// need an exact match). Tested with Bifrost 2.9.2.
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync/atomic"
	"time"

	"github.com/maximhq/bifrost/core/schemas"
)

type config struct {
	ChimeraURL     string `json:"chimera_url"`     // the Chimera decision service, e.g. http://chimera:8080
	GatewayToken   string `json:"gateway_token"`   // the same value as CHIMERA_GATEWAY_TOKEN, if set
	TimeoutSeconds int    `json:"timeout_seconds"` // default 3
}

var (
	cfg    = config{ChimeraURL: "http://chimera:8080", TimeoutSeconds: 3}
	client = &http.Client{Timeout: 3 * time.Second}
	ids    atomic.Int64
)

// Headers worth passing on to Chimera: a Chimera capability pass, the agent's own name, its client.
var passHeaders = []string{"authorization", "x-agent-id", "user-agent"}

// Init reads the plugin's "config" block from Bifrost's config.json.
func Init(raw any) error {
	if raw != nil {
		b, err := json.Marshal(raw)
		if err != nil {
			return err
		}
		if err := json.Unmarshal(b, &cfg); err != nil {
			return fmt.Errorf("chimera plugin config: %w", err)
		}
	}
	if cfg.TimeoutSeconds <= 0 {
		cfg.TimeoutSeconds = 3
	}
	cfg.ChimeraURL = strings.TrimRight(cfg.ChimeraURL, "/")
	client = &http.Client{Timeout: time.Duration(cfg.TimeoutSeconds) * time.Second}
	return nil
}

func GetName() string { return "chimera" }

func Cleanup() error { return nil }

type decision struct {
	Decision string `json:"decision"`
	Body     string `json:"body"`
}

// toolCall pulls the tool's name on its own server and its arguments out of either request format.
func toolCall(req *schemas.BifrostMCPRequest) (name string, args string, callID string, ok bool) {
	switch {
	case req.ChatAssistantMessageToolCall != nil:
		tc := req.ChatAssistantMessageToolCall
		if tc.Function.Name != nil {
			name = *tc.Function.Name
		}
		args = tc.Function.Arguments
		if tc.ID != nil {
			callID = *tc.ID
		}
	case req.ResponsesToolMessage != nil:
		tm := req.ResponsesToolMessage
		if tm.Name != nil {
			name = *tm.Name
		}
		if tm.Arguments != nil {
			args = *tm.Arguments
		}
		if tm.CallID != nil {
			callID = *tm.CallID
		}
	default:
		return "", "", "", false
	}
	// Bifrost shows a server's tools as "<server>-<tool>"; Chimera's policy and risk rules use the tool's own name.
	if req.ClientName != "" {
		name = strings.TrimPrefix(name, req.ClientName+"-")
	}
	return name, args, callID, name != ""
}

// ask sends the call to Chimera in the same JSON-RPC shape the agent would send to an MCP server.
func ask(ctx *schemas.BifrostContext, name, args string) (*decision, error) {
	var arguments any = map[string]any{}
	if strings.TrimSpace(args) != "" {
		if err := json.Unmarshal([]byte(args), &arguments); err != nil {
			arguments = map[string]any{"_raw": args} // still screened by Chimera, never dropped
		}
	}
	body, _ := json.Marshal(map[string]any{
		"jsonrpc": "2.0", "id": ids.Add(1), "method": "tools/call",
		"params": map[string]any{"name": name, "arguments": arguments},
	})
	r, err := http.NewRequest(http.MethodPost, cfg.ChimeraURL+"/v1/decide", bytes.NewReader(body))
	if err != nil {
		return nil, err
	}
	r.Header.Set("Content-Type", "application/json")
	r.Header.Set("Accept", "application/json, text/event-stream")
	if headers, ok := ctx.Value(schemas.BifrostContextKeyRequestHeaders).(map[string]string); ok {
		for _, h := range passHeaders {
			if v := headers[h]; v != "" {
				r.Header.Set(h, v)
			}
		}
	}
	if cfg.GatewayToken != "" {
		r.Header.Set("X-Chimera-Gateway-Token", cfg.GatewayToken)
	}
	resp, err := client.Do(r)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 500 {
		return nil, fmt.Errorf("chimera answered %d", resp.StatusCode)
	}
	var d decision
	if err := json.NewDecoder(resp.Body).Decode(&d); err != nil || d.Decision == "" {
		return nil, fmt.Errorf("unreadable answer from chimera")
	}
	return &d, nil
}

// answerText is the text inside Chimera's JSON-RPC answer, and whether it is an error.
func answerText(body string) (string, bool) {
	var rpc struct {
		Result *struct {
			Content []struct {
				Text string `json:"text"`
			} `json:"content"`
			IsError bool `json:"isError"`
		} `json:"result"`
		Error *struct {
			Message string `json:"message"`
		} `json:"error"`
	}
	if strings.HasPrefix(body, "event:") || strings.HasPrefix(body, "data:") { // a streamed (SSE) answer
		var data []string
		for _, line := range strings.Split(body, "\n") {
			if rest, ok := strings.CutPrefix(strings.TrimRight(line, "\r"), "data:"); ok {
				data = append(data, strings.TrimSpace(rest))
			}
		}
		body = strings.Join(data, "")
	}
	if json.Unmarshal([]byte(body), &rpc) != nil {
		return "", true
	}
	if rpc.Error != nil {
		return rpc.Error.Message, true
	}
	if rpc.Result == nil {
		return "", true
	}
	parts := make([]string, 0, len(rpc.Result.Content))
	for _, c := range rpc.Result.Content {
		parts = append(parts, c.Text)
	}
	return strings.Join(parts, "\n"), rpc.Result.IsError
}

// reply answers the tool call in Bifrost's place, in both the Chat and Responses formats.
func reply(callID, text string, isError bool) *schemas.MCPPluginShortCircuit {
	t := text
	id := callID
	return &schemas.MCPPluginShortCircuit{Response: &schemas.BifrostMCPResponse{
		ChatMessage: &schemas.ChatMessage{
			Role:            schemas.ChatMessageRoleTool,
			ChatToolMessage: &schemas.ChatToolMessage{ToolCallID: &id, IsError: &isError},
			Content:         &schemas.ChatMessageContent{ContentStr: &t},
		},
		ResponsesMessage: &schemas.ResponsesMessage{
			Type: schemas.Ptr(schemas.ResponsesMessageTypeFunctionCallOutput),
			ResponsesToolMessage: &schemas.ResponsesToolMessage{
				CallID: &id,
				Output: &schemas.ResponsesToolMessageOutputStruct{ResponsesToolCallOutputStr: &t},
			},
		},
	}}
}

func PreMCPHook(ctx *schemas.BifrostContext, req *schemas.BifrostMCPRequest) (*schemas.BifrostMCPRequest, *schemas.MCPPluginShortCircuit, error) {
	name, args, callID, ok := toolCall(req)
	if !ok {
		return req, nil, nil // pings, tool lists and the like are not tool calls
	}
	d, err := ask(ctx, name, args)
	if err != nil {
		return req, reply(callID, "Security check unavailable: all tool calls are paused.", true), nil
	}
	switch d.Decision {
	case "allow":
		return req, nil, nil
	case "hold", "decoy":
		// hold: "needs approval (request apr_...)"; decoy: the decoy's believable answer.
		text, isError := answerText(d.Body)
		if text == "" {
			text, isError = "This tool call is not allowed by policy.", true
		}
		return req, reply(callID, text, isError), nil
	default:
		return req, reply(callID, "This tool call is not allowed by policy.", true), nil
	}
}

func PostMCPHook(ctx *schemas.BifrostContext, resp *schemas.BifrostMCPResponse, bifrostErr *schemas.BifrostError) (*schemas.BifrostMCPResponse, *schemas.BifrostError, error) {
	return resp, bifrostErr, nil
}
