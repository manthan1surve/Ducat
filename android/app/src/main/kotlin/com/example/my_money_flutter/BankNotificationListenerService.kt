package com.example.my_money_flutter

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.util.Locale

class BankNotificationListenerService : NotificationListenerService() {

    companion object {
        // SMS/RCS messaging apps that deliver bank alerts and RCS transaction notices.
        private val allowedMessagingPackages = setOf(
            "com.google.android.apps.messaging",
            "com.samsung.android.messaging",
            "com.android.mms",
            "com.oneplus.mms",
            "com.coloros.sms",
            "com.xiaomi.mms",
            "com.vivo.message",
            "com.motorola.messaging",
            "com.nothing.mms",
            "com.sonyericsson.conversations"
        )

        // Known UPI & Indian payment / banking apps.
        private val allowedPaymentPackages = setOf(
            "com.google.android.apps.nbu.paisa.user", // Google Pay
            "com.phonepe.app",                        // PhonePe
            "net.one97.paytm",                        // Paytm
            "in.org.npci.upiapp",                     // BHIM
            "com.dreamplug.androidapp",               // CRED
            "com.snapwork.hdfc",                      // HDFC Bank
            "com.hdfcbank.payzapp",                   // PayZapp
            "com.csam.icici.bank.imobile",            // iMobile ICICI
            "com.sbi.lotusintouch",                   // YONO SBI
            "com.sbi.SBIFreedomPlus",                 // SBI Freedom
            "com.axis.mobile",                        // Axis Mobile
            "com.msf.kbank.mobile",                   // Kotak 811
            "com.kotak.mobile",                       // Kotak Bank
            "com.Version1",                           // PNB ONE (legacy)
            "com.pnb.one",                            // PNB ONE
            "com.bankofbaroda.mconnect",              // bob World
            "com.canarabank.mobility",                // Canara ai1
            "com.infrasoft.uboi",                     // Union Bank
            "com.fss.indus",                          // IndusMobile
            "com.fedmobile",                          // FedMobile
            "com.idfcfirstbank.optimus",              // IDFC FIRST
            "com.fampay.in",                          // FamPay
            "money.jupiter",                          // Jupiter
            "com.epifi.paisa",                        // Fi Money
            "com.niyo.global",                        // Niyo
            "indwin.c3.shareapp",                     // slice
            "com.mobikwik_new",                       // MobiKwik
            "com.freecharge.android",                 // Freecharge
            "com.bharatpe.app",                       // BharatPe
            "com.naviapp"                             // Navi
        )

        // Explicit blocklist for email, chat, social, browser, shopping, food, & travel apps.
        private val blockedPackageSubstrings = listOf(
            "gm",          // com.google.android.gm (Gmail) - checked safely below
            "mail",
            "outlook",
            "yahoo",
            "protonmail",
            "spark",
            "whatsapp",
            "telegram",
            "instagram",
            "facebook",
            "twitter",
            "reddit",
            "discord",
            "slack",
            "signal",
            "snapchat",
            "youtube",
            "chrome",
            "firefox",
            "brave",
            "opera",
            "amazon",
            "flipkart",
            "myntra",
            "meesho",
            "ajio",
            "nykaa",
            "swiggy",
            "zomato",
            "blinkit",
            "zepto",
            "instamart",
            "bigbasket",
            "ubercab",
            "olacabs",
            "rapido",
            "makemytrip",
            "goibibo",
            "bookmyshow"
        )

        private val trustedBankKeywords = listOf(
            "bank", "nkgsb", "upi", "hdfc", "icici", "sbi", "kotak", "axis",
            "canara", "baroda", "idfc", "indusind", "federal", "paytm", "phonepe"
        )

        internal fun isAllowedSourcePackage(pkg: String): Boolean {
            val lower = pkg.lowercase(Locale.US)
            if (lower == "com.google.android.gm") return false
            if (allowedMessagingPackages.contains(pkg)) return true
            if (allowedPaymentPackages.contains(pkg)) return true
            if (blockedPackageSubstrings.any { it != "gm" && lower.contains(it) }) return false
            return trustedBankKeywords.any { lower.contains(it) }
        }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (!TransactionNotificationHelper.isAlertsEnabled(applicationContext)) return

        val pkg = sbn.packageName ?: return
        // Never react to notifications posted by Ducat itself.
        if (pkg == packageName) return
        // Ignore email, chat, social, shopping, food, browser, and unknown non-bank apps.
        if (!isAllowedSourcePackage(pkg)) return

        val notification = sbn.notification ?: return
        if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
        if ((notification.flags and Notification.FLAG_ONGOING_EVENT) != 0) return

        val extras = notification.extras ?: return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
        val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString() ?: ""
        val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: ""

        val body = if (bigText.length >= text.length) bigText else text
        val combined = "$title\n$body".trim()
        if (combined.isEmpty()) return

        val requireStrongAnchor = allowedMessagingPackages.contains(pkg)
        val parsed = BankMessageParser.parse(
            combined,
            sbn.postTime,
            requireBankAnchor = requireStrongAnchor
        ) ?: return
        if (BankMessageParser.isDuplicateAndMark(applicationContext, parsed)) return

        TransactionNotificationHelper.showTransactionNotification(applicationContext, parsed)
    }
}
