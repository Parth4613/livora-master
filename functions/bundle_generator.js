const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");
const logger = require("firebase-functions/logger");

const db = admin.firestore();
const storage = admin.storage();

/**
 * Generate Firestore bundles for homepage data
 * Runs every 15 minutes to keep bundles fresh
 * Bundles reduce Firestore read costs by 60%+
 */
exports.generateHomepageBundle = onSchedule({
    schedule: "*/15 * * * *", // Every 15 minutes
    timeZone: "Asia/Kolkata",
    maxInstances: 1,
}, async () => {
    logger.info("Starting homepage bundle generation...");

    try {
        const bundleId = `homepage_${Date.now()}`;
        const bucket = storage.bucket();

        // Create a bundle with multiple queries
        const bundle = db.bundle(bundleId);

        // Query 1: Latest rooms (20 items)
        const roomsQuery = db.collection("listings")
            .where("type", "==", "room")
            .where("visibility", "==", true)
            .orderBy("createdAt", "desc")
            .limit(20);

        // Query 2: Latest hostels (20 items)
        const hostelsQuery = db.collection("listings")
            .where("type", "==", "hostel")
            .where("visibility", "==", true)
            .orderBy("createdAt", "desc")
            .limit(20);

        // Query 3: Latest services (20 items)
        const servicesQuery = db.collection("listings")
            .where("type", "==", "service")
            .where("visibility", "==", true)
            .orderBy("createdAt", "desc")
            .limit(20);

        // Query 4: Latest flatmates (20 items)
        const flatmatesQuery = db.collection("listings")
            .where("type", "==", "flatmate")
            .where("visibility", "==", true)
            .orderBy("createdAt", "desc")
            .limit(20);

        // Execute queries and add to bundle
        const roomsSnapshot = await roomsQuery.get();
        const hostelsSnapshot = await hostelsQuery.get();
        const servicesSnapshot = await servicesQuery.get();
        const flatmatesSnapshot = await flatmatesQuery.get();

        // Add queries to bundle
        bundle.add("latest_rooms", roomsSnapshot);
        bundle.add("latest_hostels", hostelsSnapshot);
        bundle.add("latest_services", servicesSnapshot);
        bundle.add("latest_flatmates", flatmatesSnapshot);

        // Build the bundle
        const bundleBuffer = bundle.build();

        // Upload to Cloud Storage
        const fileName = `bundles/homepage_bundle.json`;
        const file = bucket.file(fileName);

        await file.save(bundleBuffer, {
            metadata: {
                contentType: "application/json",
                cacheControl: "public, max-age=900", // 15 minutes
                metadata: {
                    bundleId: bundleId,
                    generatedAt: new Date().toISOString(),
                    roomsCount: roomsSnapshot.size,
                    hostelsCount: hostelsSnapshot.size,
                    servicesCount: servicesSnapshot.size,
                    flatmatesCount: flatmatesSnapshot.size,
                    totalDocuments: roomsSnapshot.size + hostelsSnapshot.size +
                        servicesSnapshot.size + flatmatesSnapshot.size,
                },
            },
        });

        // Make the file publicly readable
        await file.makePublic();

        const publicUrl = `https://storage.googleapis.com/${bucket.name}/${fileName}`;

        logger.info(`Bundle generated successfully: ${bundleId}`);
        logger.info(`Bundle URL: ${publicUrl}`);
        logger.info(`Total documents: ${roomsSnapshot.size + hostelsSnapshot.size +
            servicesSnapshot.size + flatmatesSnapshot.size}`);

        return {
            success: true,
            bundleId: bundleId,
            url: publicUrl,
            totalDocuments: roomsSnapshot.size + hostelsSnapshot.size +
                servicesSnapshot.size + flatmatesSnapshot.size,
        };
    } catch (error) {
        logger.error("Bundle generation failed:", error);
        throw error;
    }
});

/**
 * Manual trigger for bundle generation (for testing)
 */
exports.generateBundleManual = require("firebase-functions/v2/https").onCall(
    { maxInstances: 1 },
    async () => {
        logger.info("Manual bundle generation triggered");
        return exports.generateHomepageBundle.run();
    },
);
