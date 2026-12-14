import type { ApiStreamUsageChunk } from "../../transform/stream"

/** Prefix Task matches to ask before any resend of a blocked stop. */
export const BLOCKED_FINISH_REASON_MESSAGE =
	"Gemini stopped the response before completion (blocked finish reason). " +
	"The same request will likely stop again. Retry only if you changed the prompt."

// String literals follow the SDK FinishReason enum values. A value import
// here would break suites that mock @google/genai without the enum.
const BLOCKED_FINISH_REASONS: ReadonlySet<string> = new Set<string>([
	"SAFETY",
	"RECITATION",
	"PROHIBITED_CONTENT",
	"BLOCKLIST",
	"SPII",
	"LANGUAGE",
	"OTHER",
	"MALFORMED_FUNCTION_CALL",
	"UNEXPECTED_TOOL_CALL",
])

export function isBlockedFinishReason(finishReason: string | undefined): boolean {
	return finishReason !== undefined && BLOCKED_FINISH_REASONS.has(finishReason)
}

/** An error that carries the stopped response usage onto the request row. */
export class BlockedFinishReasonError extends Error {
	readonly usage?: ApiStreamUsageChunk

	constructor(message: string, usage?: ApiStreamUsageChunk) {
		super(message)
		this.name = "BlockedFinishReasonError"
		this.usage = usage
	}
}

/** True when the error carries a blocked Gemini finish reason stop. */
export function isBlockedFinishReasonError(error: unknown): error is BlockedFinishReasonError {
	return error instanceof BlockedFinishReasonError
}
