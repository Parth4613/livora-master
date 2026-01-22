package com.example.buddy

import android.os.Bundle
import android.app.Activity
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.razorpay.Checkout
import com.razorpay.PaymentResultWithDataListener
import com.razorpay.PaymentData
import com.razorpay.ExternalWalletListener
import org.json.JSONObject

class MainActivity: FlutterActivity(), PaymentResultWithDataListener, ExternalWalletListener {
    private val CHANNEL = "com.example.buddy/razorpay"
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "startPayment") {
                this.pendingResult = result
                val arguments = call.arguments as Map<String, Any>
                startPayment(arguments)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun startPayment(arguments: Map<String, Any>) {
        val checkout = Checkout()
        // Ideally set image from drawable or url if provided
        // checkout.setImage(R.drawable.logo)
        
        if (arguments.containsKey("key")) {
            checkout.setKeyID(arguments["key"] as String)
        }

        try {
            val options = JSONObject()
            
            // Standard options
            options.put("name", arguments["name"])
            options.put("description", arguments["description"])
            options.put("order_id", arguments["order_id"])
            options.put("currency", arguments["currency"])
            options.put("amount", arguments["amount"])

            if (arguments.containsKey("prefill")) {
                val prefill = arguments["prefill"] as Map<String, Any>
                val prefillJson = JSONObject()
                prefill.forEach { (k, v) -> prefillJson.put(k, v) }
                options.put("prefill", prefillJson)
            }

            if (arguments.containsKey("notes")) {
                val notes = arguments["notes"] as Map<String, Any>
                val notesJson = JSONObject()
                notes.forEach { (k, v) -> notesJson.put(k, v) }
                options.put("notes", notesJson)
            }
            
            if (arguments.containsKey("theme")) {
                 val theme = arguments["theme"] as Map<String, Any>
                 val themeJson = JSONObject()
                 theme.forEach { (k, v) -> themeJson.put(k, v) }
                 options.put("theme", themeJson)
            }

            val activity: android.app.Activity = this
            checkout.open(activity, options)

        } catch (e: Exception) {
            pendingResult?.error("INIT_ERROR", "Error starting Razorpay: ${e.message}", null)
            pendingResult = null
        }
    }

    override fun onPaymentSuccess(razorpayPaymentID: String?, paymentData: PaymentData?) {
        if (pendingResult != null) {
            val response = HashMap<String, String>()
            response["razorpay_payment_id"] = paymentData?.paymentId ?: ""
            response["razorpay_order_id"] = paymentData?.orderId ?: ""
            response["razorpay_signature"] = paymentData?.signature ?: ""
            
            pendingResult?.success(response)
            pendingResult = null
        }
    }

    override fun onPaymentError(code: Int, response: String?, paymentData: PaymentData?) {
        if (pendingResult != null) {
            pendingResult?.error("PAYMENT_ERROR", response ?: "Verification failed", code.toString())
            pendingResult = null
        }
    }

    override fun onExternalWalletSelected(walletName: String?, paymentData: PaymentData?) {
         if (pendingResult != null) {
            pendingResult?.error("EXTERNAL_WALLET", "External Wallet Selected: $walletName", null)
            pendingResult = null
        }
    }
}
