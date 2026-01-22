/**
 * Import function triggers from their respective submodules:
 *
 * const {onCall} = require("firebase-functions/v2/https");
 * const {onDocumentWritten} = require("firebase-functions/v2/firestore");
 *
 * See a full list of supported triggers at https://firebase.google.com/docs/functions
 */

const { setGlobalOptions } = require("firebase-functions");
const { onCall } = require("firebase-functions/v2/https");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const logger = require("firebase-functions/logger");

// Initialize Firebase Admin
const admin = require("firebase-admin");
admin.initializeApp();

const db = admin.firestore();
const messaging = admin.messaging();
const rtdb = admin.database(); // For Realtime Database operations
const functionCache = require("./function_cache"); // Import function cache

// For cost control, you can set the maximum number of containers that can be
// running at the same time. This helps mitigate the impact of unexpected
// traffic spikes by instead instead downgrading performance. This limit is a
// per-function limit. You can override the limit for each function using the
// `maxInstances` option in the function's options, e.g.
// `onRequest({ maxInstances: 5 }, (req, res) => { ... })`.
// NOTE: setGlobalOptions does not apply to functions using the v1 API. V1
// functions should each use functions.runWith({ maxInstances: 10 }) instead.
// In the v1 API, each function can only serve one request per container, so
// this will be the maximum concurrent request count.
setGlobalOptions({ maxInstances: 10 });

// Callable function to send chat notifications directly without saving to Firestore
exports.sendChatNotification = onCall(
  { maxInstances: 10 },
  async (request) => {
    const startTime = Date.now();
    try {
      const { receiverId, senderId, senderName, message, chatRoomId } = request.data;

      // Validate required parameters
      if (!receiverId || !senderId || !senderName || !message || !chatRoomId) {
        throw new Error("Missing required parameters: receiverId, senderId, " +
          "senderName, message, chatRoomId");
      }

      logger.info(`Sending notification to ${receiverId} from ${senderName}`);

      // Check cache first
      let receiverData = functionCache.getUser(receiverId);

      if (!receiverData) {
        // Get the receiver's data from Firestore
        const receiverDoc = await db.collection("users").doc(receiverId).get();

        if (!receiverDoc.exists) {
          logger.info(`Receiver ${receiverId} not found`);
          return { success: false, error: "Receiver not found" };
        }

        receiverData = receiverDoc.data();
        // Cache for future use
        functionCache.cacheUser(receiverId, receiverData);
      } else {
        logger.info(`User ${receiverId} loaded from cache`);
      }

      // Check if receiver is currently in a chat with the sender
      if (receiverData.isOnline && receiverData.currentChatRoom) {
        const currentChatRoom = receiverData.currentChatRoom;
        if (currentChatRoom.includes(senderId)) {
          logger.info(`Receiver ${receiverId} is currently in chat with ` +
            `${senderId}, skipping notification`);
          return {
            success: true,
            skipped: true,
            reason: "User is in chat with sender",
          };
        }
      }

      const fcmToken = receiverData.fcmToken;

      if (!fcmToken) {
        logger.info(`No FCM token found for receiver ${receiverId}`);
        return { success: false, error: "Receiver has no FCM token" };
      }

      // Prepare the notification message
      const notificationMessage = {
        token: fcmToken,
        notification: {
          title: senderName,
          body: message,
        },
        data: {
          type: "chat_message",
          senderId: senderId,
          senderName: senderName,
          chatRoomId: chatRoomId,
          message: message,
          click_action: "FLUTTER_NOTIFICATION_CLICK",
        },
        android: {
          notification: {
            channelId: "chat_notifications",
            priority: "high",
            defaultSound: true,
            defaultVibrateTimings: true,
          },
        },
        apns: {
          payload: {
            aps: {
              sound: "default",
              badge: 1,
            },
          },
        },
      };

      // Send the notification
      const response = await messaging.send(notificationMessage);
      logger.info(`Successfully sent notification: ${response}`);

      const executionTime = Date.now() - startTime;
      logger.info(`Function execution time: ${executionTime}ms`);

      return { success: true, messageId: response, executionTime };
    } catch (error) {
      const executionTime = Date.now() - startTime;
      logger.error("Error sending notification:", error);
      logger.info(`Function execution time (failed): ${executionTime}ms`);
      throw new Error(`Failed to send notification: ${error.message}`);
    }
  },
);

// Cloud Function to delete expired listings after 24 hours of expiration
// Runs every hour to check for expired listings
exports.deleteExpiredListings = onSchedule(
  {
    schedule: "15 0 * * *", // Cron expression: 12:15 AM UTC
    timeZone: "UTC",
    maxInstances: 1,
  },
  async (event) => {
    try {
      logger.info("Starting cleanup of expired listings...");

      const cutoffTime = new Date();
      cutoffTime.setHours(cutoffTime.getHours() - 24); // 24 hours ago
      let totalDeleted = 0;

      // Query Unified 'listings' collection
      try {
        // Query Firestore for expired listings
        // Note: We check for 'expiryDate' which should be set on listing creation
        const expiredListingsSnapshot = await db
          .collection('listings')
          .where("expiryDate", "<", cutoffTime)
          .where("visibility", "==", true)  // Only hide visible ones
          .limit(500)  // Process in batches
          .get();

        if (expiredListingsSnapshot.empty) {
          logger.info(`No expired listings found in 'listings' collection`);
          return;
        }

        // Update expired listings to hidden (don't delete, just hide)
        const batch = db.batch();
        expiredListingsSnapshot.docs.forEach((doc) => {
          batch.update(doc.ref, {
            visibility: false,
            status: 'expired',
            expiredAt: admin.firestore.FieldValue.serverTimestamp()
          });
        });

        await batch.commit();
        totalDeleted = expiredListingsSnapshot.docs.length;

        logger.info(`Hidden ${totalDeleted} expired listings`);
      } catch (error) {
        logger.error(`Error cleaning up listings:`, error);
      }

      logger.info(`Expired listings cleanup completed. Total listings hidden: ${totalDeleted}`);
    } catch (error) {
      logger.error("Error during expired listings cleanup:", error);
      throw error;
    }
  },
);


// ... existing code ...

// Rate limiting (Phase 5.1 - Abuse Prevention)
const rateLimiter = require('./rate_limiter');

exports.checkRateLimit = onCall({ maxInstances: 5 }, async (request) => {
  const { action } = request.data;
  const userId = request.auth?.uid;

  if (!userId) {
    throw new Error("Authentication required");
  }

  if (!action || !['listings', 'subscriptions', 'messages'].includes(action)) {
    throw new Error("Invalid action. Must be: listings, subscriptions, or messages");
  }

  const result = await rateLimiter.checkRateLimit(userId, action);
  logger.info(`Rate limit check for ${userId} (${action}): ${result.allowed ? 'allowed' : 'blocked'}`);

  return result;
});

exports.getRateLimitStatus = onCall({ maxInstances: 5 }, async (request) => {
  const { action } = request.data;
  const userId = request.auth?.uid;

  if (!userId) {
    throw new Error("Authentication required");
  }

  const result = await rateLimiter.getRateLimitStatus(userId, action);
  return result;
});

// User reporting (Phase 5.4 - Abuse Prevention)
const reportHandler = require('./report_handler');
exports.reportContent = reportHandler.reportContent;
exports.getReports = reportHandler.getReports;

// Payment Service (Unified)
const paymentService = require('./payment_service');
exports.createPaymentOrder = paymentService.createPaymentOrder;
exports.verifyPaymentSignature = paymentService.verifyPaymentSignature;
exports.handleRazorpayWebhook = paymentService.handleRazorpayWebhook;
exports.handleRazorpayWebhookV2 = paymentService.handleRazorpayWebhookV2;
exports.retryFailedFulfillments = paymentService.retryFailedFulfillments;

// Chat cleanup (Phase 3.5 - Message Partitioning)
const chatCleanup = require('./chat_cleanup');
exports.cleanupOldChatPartitions = chatCleanup.cleanupOldChatPartitions;

// Bundle generation (Phase 4.1 - Cost Optimization)
const bundleGenerator = require('./bundle_generator');
exports.generateHomepageBundle = bundleGenerator.generateHomepageBundle;
exports.generateBundleManual = bundleGenerator.generateBundleManual;
