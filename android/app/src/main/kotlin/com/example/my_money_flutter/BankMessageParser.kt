package com.example.my_money_flutter

import android.content.Context
import java.util.Locale
import java.util.regex.Pattern

data class ParsedBankMessage(
    val kind: String, // "debit", "sent", "received"
    val amount: Double,
    val accountHint: String,
    val note: String,
    val rawText: String,
    val timestampMs: Long,
    val refId: String = ""
) {
    val defaultTransactionType: String
        get() = when (kind) {
            "received" -> "income"
            else -> "expense"
        }
}

object BankMessageParser {
    private val otpOrSpamRegex = Regex(
        """\b(otp|one\s*time\s*password|verification\s*code|login\s*code|cvv|pin\s*is|offer|cashback|discount|coupon|voucher|promo(?:code)?|flat\s+off|up\s*to|scratch\s*card|reward\s*points|pre-?approved|eligible\s+for|apply\s+now|instant\s+loan|loan\s+offer|credit\s+limit|collect\s+request|requested\s+(?:rs|inr|₹)|pay\s+now|due\s+(?:on|soon|today)|bill\s+(?:is\s+)?due|reminder|auto-?pay\s+reminder|failed|declined|unsuccessful|rejected|cancelled|canceled|insufficient|e-?statement|newsletter|unsubscribe|order\s+confirmed)\b""",
        RegexOption.IGNORE_CASE
    )

    // Strong evidence that a message is an actual bank/UPI transaction rather than casual text or promo.
    private val bankAnchorRegex = Regex(
        """\b(a/c|ac\s*(?:no|x|\*|\d)|acct|account|card\s*(?:no|x|\*|\d|ending)|upi|imps|neft|rtgs|utr|rrn|txn|ref\s*(?:no|#|:)?|vpa|bank|wallet)\b|upi/(?:debit|credit)|\b(?:debited\s+from|credited\s+to|withdrawn\s+from|received\s+in|deposited\s+(?:in|to)|spent\s+(?:on|at))\b""",
        RegexOption.IGNORE_CASE
    )

    // Strip balance clauses so we never pick "Clr bal Rs.3685.60" as the transaction amount.
    private val balanceClauseRegex = Regex(
        """(clr\s*bal|avl\s*bal|available\s*bal(?:ance)?|bal(?:ance)?\s*(?:is|:))\b.*$""",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
    )

    private val notYouRegex = Regex(
        """not\s*you\s*\?.*$""",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL)
    )

    private val currencyAmountRegex = Pattern.compile(
        """(?:rs\.?|inr|₹)\s*([0-9,]+(?:\.[0-9]{1,2})?)""",
        Pattern.CASE_INSENSITIVE
    )

    private val accountRegex = Pattern.compile(
        """(?:a/c|ac|acct|account)\s*(?:no\.?\s*)?([xX*]*\d{3,4})""",
        Pattern.CASE_INSENSITIVE
    )

    private val upiPathRegex = Pattern.compile(
        """UPI/(?:DEBIT|CREDIT)/[^/]+/([^/\s]+)/([^\n.]+)""",
        Pattern.CASE_INSENSITIVE
    )

    private val atmRegex = Pattern.compile(
        """ATM\+([A-Za-z0-9,.\-/\s]+?)(?:\.|$)""",
        Pattern.CASE_INSENSITIVE
    )

    // Extracts 10–18 digit UPI / IMPS / NEFT / bank reference numbers (UTR / RRN / Ref).
    private val refIdRegex = Pattern.compile(
        """(?:upi/(?:debit|credit)/|(?:ref|utr|rrn|txn|txnid|upi\s*ref)\s*(?:no\.?|id|#|:|\s)\s*)([A-Za-z0-9]{10,18})\b""",
        Pattern.CASE_INSENSITIVE
    )

    // Order matters: check "sent" BEFORE "debit" because messages like
    // "Sent Rs.1350.00 from NKGSB Bank A/C X544 ... UPI/DEBIT/..." contain both.
    private val sentRegex = Regex(
        """\b(sent|paid|transferred|transfer)\b""",
        RegexOption.IGNORE_CASE
    )
    private val receivedRegex = Regex(
        """\b(received|credited|credit|deposited|refund(?:ed)?)\b|upi/credit""",
        RegexOption.IGNORE_CASE
    )
    private val debitRegex = Regex(
        """\b(debited|debit|withdrawn|spent|purchased|deducted)\b""",
        RegexOption.IGNORE_CASE
    )

    // 10 min window for duplicate SMS + bank push when no distinct ref ID is present.
    private const val DEDUP_WINDOW_MS = 600_000L
    // 24 hour window for identical UPI/UTR/RRN reference IDs.
    private const val REF_DEDUP_WINDOW_MS = 86_400_000L
    // 20 sec burst echo window (same amount across SMS broadcast + notification listener).
    private const val BURST_DEDUP_WINDOW_MS = 20_000L
    private const val DEDUP_PREFS_NAME = "ducat_bank_dedup_prefs"
    private const val KEY_RECENT_ENTRIES = "recent_entries"
    private val recentMessages = object : LinkedHashMap<String, Long>(64, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Long>?): Boolean {
            return size > 120
        }
    }

    fun parse(
        rawText: String,
        timestampMs: Long = System.currentTimeMillis(),
        requireBankAnchor: Boolean = true
    ): ParsedBankMessage? {
        val text = rawText.trim()
        if (text.isEmpty()) return null
        if (otpOrSpamRegex.containsMatchIn(text)) return null

        val cleanedForAmount = text
            .replace(notYouRegex, "")
            .replace(balanceClauseRegex, "")

        if (requireBankAnchor && !bankAnchorRegex.containsMatchIn(cleanedForAmount)) {
            return null
        }

        val kind = when {
            sentRegex.containsMatchIn(cleanedForAmount) -> "sent"
            receivedRegex.containsMatchIn(cleanedForAmount) -> "received"
            debitRegex.containsMatchIn(cleanedForAmount) -> "debit"
            else -> return null
        }

        val amount = extractAmount(cleanedForAmount) ?: return null
        if (amount <= 0.0) return null

        val accountHint = extractAccountHint(text)
        val note = extractNote(cleanedForAmount, kind)
        val refId = extractRefId(text)

        return ParsedBankMessage(
            kind = kind,
            amount = amount,
            accountHint = accountHint,
            note = note,
            rawText = text,
            timestampMs = timestampMs,
            refId = refId
        )
    }

    @Synchronized
    fun isDuplicateAndMark(context: Context, parsed: ParsedBankMessage): Boolean {
        val now = System.currentTimeMillis()
        // Normalize "sent" and "debit" to "out" so an SMS ("debited") and a UPI/app alert ("sent")
        // for the same transaction deduplicate properly even if accountHint is omitted in one of them.
        val direction = if (parsed.kind == "received") "in" else "out"
        val formattedAmt = String.format(Locale.US, "%.2f", parsed.amount)
        val baseKey = "$direction|$formattedAmt"
        val burstKey = "amt|$formattedAmt"
        val refKey = if (parsed.refId.isNotEmpty()) "ref|${parsed.refId.lowercase(Locale.US)}" else ""

        val prefs = context.applicationContext.getSharedPreferences(DEDUP_PREFS_NAME, Context.MODE_PRIVATE)
        // Always merge from SharedPreferences so SMS receiver + NotificationListener stay in sync.
        val saved = prefs.getString(KEY_RECENT_ENTRIES, null)
        if (!saved.isNullOrEmpty()) {
            for (entry in saved.split(";")) {
                val parts = entry.split("=")
                if (parts.size == 2) {
                    val key = parts[0]
                    val ts = parts[1].toLongOrNull() ?: continue
                    val maxAge = if (key.startsWith("ref|")) REF_DEDUP_WINDOW_MS else DEDUP_WINDOW_MS
                    if ((now - ts) < maxAge) {
                        val existing = recentMessages[key]
                        if (existing == null || ts > existing) {
                            recentMessages[key] = ts
                        }
                    }
                }
            }
        }

        // Prune expired entries using per-key retention windows.
        val iter = recentMessages.entries.iterator()
        while (iter.hasNext()) {
            val e = iter.next()
            val maxAge = if (e.key.startsWith("ref|")) REF_DEDUP_WINDOW_MS else DEDUP_WINDOW_MS
            if ((now - e.value) >= maxAge) {
                iter.remove()
            }
        }

        // 1. Exact UPI/UTR/RRN match within 24 hours -> definitely the same transaction.
        if (refKey.isNotEmpty()) {
            val prevRef = recentMessages[refKey]
            if (prevRef != null && (now - prevRef) < REF_DEDUP_WINDOW_MS) {
                return true
            }
        } else {
            // Only apply burst/amount-window dedup when no distinct ref ID proves it's a new tx.
            val prevBurst = recentMessages[burstKey]
            if (prevBurst != null && (now - prevBurst) < BURST_DEDUP_WINDOW_MS) {
                return true
            }
            val previous = recentMessages[baseKey]
            if (previous != null && (now - previous) < DEDUP_WINDOW_MS) {
                return true
            }
        }

        // Also suppress identical amount+direction if a second message WITHOUT a ref ID arrives
        // right after one WITH a ref ID (e.g. GPay alert with no ref + bank SMS with ref).
        val prevAmtNoRef = recentMessages[baseKey]
        if (refKey.isNotEmpty() && prevAmtNoRef != null && (now - prevAmtNoRef) < DEDUP_WINDOW_MS) {
            // Check if the previous alert had a different ref ID recorded for this same amount.
            val prevRefForAmt = recentMessages.keys.any {
                it.startsWith("amtref|$baseKey|") && it != "amtref|$baseKey|$refKey" &&
                    (now - (recentMessages[it] ?: 0L)) < DEDUP_WINDOW_MS
            }
            if (!prevRefForAmt) {
                // Record this ref ID too so future retries match by refKey immediately.
                recentMessages[refKey] = now
                recentMessages["amtref|$baseKey|$refKey"] = now
                val serialized = recentMessages.entries.joinToString(";") { "${it.key}=${it.value}" }
                prefs.edit().putString(KEY_RECENT_ENTRIES, serialized).commit()
                return true
            }
        }

        recentMessages[burstKey] = now
        recentMessages[baseKey] = now
        if (refKey.isNotEmpty()) {
            recentMessages[refKey] = now
            recentMessages["amtref|$baseKey|$refKey"] = now
        }
        val serialized = recentMessages.entries.joinToString(";") { "${it.key}=${it.value}" }
        prefs.edit().putString(KEY_RECENT_ENTRIES, serialized).commit()
        return false
    }

    private fun extractRefId(text: String): String {
        val matcher = refIdRegex.matcher(text)
        if (matcher.find()) {
            val candidate = matcher.group(1)?.trim() ?: ""
            // Must contain at least 6 digits to avoid matching plain words like "TRANSACTION".
            if (candidate.count { it.isDigit() } >= 6) {
                return candidate
            }
        }
        return ""
    }

    private fun extractAmount(text: String): Double? {
        val matcher = currencyAmountRegex.matcher(text)
        if (matcher.find()) {
            val raw = matcher.group(1)?.replace(",", "") ?: return null
            return raw.toDoubleOrNull()
        }
        return null
    }

    private fun extractAccountHint(text: String): String {
        val matcher = accountRegex.matcher(text)
        if (matcher.find()) {
            return matcher.group(1)?.trim()?.uppercase(Locale.US) ?: ""
        }
        return ""
    }

    private fun extractNote(cleanedText: String, kind: String): String {
        val upiMatcher = upiPathRegex.matcher(cleanedText)
        if (upiMatcher.find()) {
            val vpa = upiMatcher.group(1)?.trim() ?: ""
            val name = upiMatcher.group(2)?.trim() ?: ""
            if (name.length >= 2) {
                return name
            }
            if (name.isNotEmpty() && vpa.isNotEmpty()) {
                return "$name ($vpa)"
            }
            if (vpa.isNotEmpty()) {
                return vpa
            }
        }

        val atmMatcher = atmRegex.matcher(cleanedText)
        if (atmMatcher.find()) {
            val location = atmMatcher.group(1)?.trim() ?: ""
            if (location.isNotEmpty()) {
                return "ATM $location"
            }
        }

        // Fallback generic merchant/counterparty extraction
        val genericPattern = Pattern.compile(
            """\b(?:to|from|at|by|via)\s+([A-Za-z0-9][A-Za-z0-9 .&@_-]{1,35}?)(?:\s+(?:on|via|ref|upi|avl|clr|$))""",
            Pattern.CASE_INSENSITIVE
        )
        val genericMatcher = genericPattern.matcher(cleanedText)
        if (genericMatcher.find()) {
            val candidate = genericMatcher.group(1)?.trim() ?: ""
            if (candidate.isNotEmpty() && !candidate.equals("NKGSB Bank", ignoreCase = true)) {
                return candidate
            }
        }

        return when (kind) {
            "sent" -> "UPI / Bank Transfer"
            "received" -> "Bank Credit"
            else -> "Bank Debit"
        }
    }
}

