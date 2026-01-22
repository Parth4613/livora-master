const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");
const logger = require("firebase-functions/logger");

const rtdb = admin.database();
const storage = admin.storage();

/**
 * Archive chat partition to Cloud Storage before deletion
 * @param {string} chatRoomId - Chat room ID
 * @param {string} partition - Partition key (YYYY_MM)
 * @param {object} partitionData - Partition data to archive
 * @return {Promise<string>} - Cloud Storage URL of archived data
 */
async function archivePartition(chatRoomId, partition, partitionData) {
    const bucket = storage.bucket();

    try {
        // Prepare archive data
        const archiveData = {
            chatRoomId: chatRoomId,
            partition: partition,
            archivedAt: new Date().toISOString(),
            messageCount: Object.keys(partitionData).length,
            messages: partitionData,
        };

        // Compress and store as JSON
        const fileName = `chat_archives/${chatRoomId}/${partition}.json`;
        const file = bucket.file(fileName);

        await file.save(JSON.stringify(archiveData, null, 2), {
            metadata: {
                contentType: "application/json",
                metadata: {
                    chatRoomId: chatRoomId,
                    partition: partition,
                    archivedAt: new Date().toISOString(),
                    messageCount: Object.keys(partitionData).length,
                },
                // Set lifecycle: delete after 1 year
                customTime: new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString(),
            },
            gzip: true, // Compress data
        });

        const publicUrl = `gs://${bucket.name}/${fileName}`;
        logger.info(`Archived partition ${chatRoomId}/${partition} to ${publicUrl}`);

        return publicUrl;
    } catch (error) {
        logger.error(`Failed to archive partition ${chatRoomId}/${partition}:`, error);
        throw error;
    }
}

/**
 * Get partition data from RTDB
 * @param {string} chatRoomId - Chat room ID
 * @param {string} partition - Partition key (YYYY_MM)
 * @return {Promise<object|null>} - Partition data or null
 */
async function getPartitionData(chatRoomId, partition) {
    try {
        const snapshot = await rtdb
            .ref(`chat_rooms/${chatRoomId}/messages/${partition}`)
            .once("value");
        return snapshot.val();
    } catch (error) {
        logger.error(`Failed to get partition data ${chatRoomId}/${partition}:`, error);
        return null;
    }
}

/**
 * Cleanup old chat message partitions (older than 30 days)
 * Archives partitions to Cloud Storage before deletion
 * Runs monthly on 1st at 3 AM IST
 */
exports.cleanupOldChatPartitions = onSchedule({
    schedule: "0 3 1 * *", // Monthly on 1st at 3 AM
    timeZone: "Asia/Kolkata",
    maxInstances: 1,
}, async () => {
    const cutoff = new Date();
    cutoff.setMonth(cutoff.getMonth() - 1); // Keep 1 month (30 days) - UPDATED FROM 3 MONTHS

    const cutoffPartition = `${cutoff.getFullYear()}_${String(cutoff.getMonth() + 1).padStart(2, "0")}`;

    logger.info(`Starting chat cleanup. Archiving and deleting partitions older than ${cutoffPartition}`);

    try {
        const roomsSnapshot = await rtdb.ref("chat_rooms").once("value");

        if (!roomsSnapshot.exists()) {
            logger.info("No chat rooms found");
            return { deletedPartitions: 0, archivedPartitions: 0 };
        }

        let deletedCount = 0;
        let archivedCount = 0;
        const promises = [];

        roomsSnapshot.forEach(roomSnap => {
            const roomId = roomSnap.key;
            const messagesSnap = roomSnap.child("messages");

            if (!messagesSnap.exists()) {
                return;
            }

            messagesSnap.forEach(partitionSnap => {
                const partition = partitionSnap.key;

                // Skip if not a valid partition format (YYYY_MM)
                if (!/^\d{4}_\d{2}$/.test(partition)) {
                    return;
                }

                // Archive and delete if older than cutoff
                if (partition < cutoffPartition) {
                    logger.info(`Scheduling archival and deletion: ${roomId}/${partition}`);

                    promises.push(
                        (async () => {
                            try {
                                // Get partition data
                                const partitionData = await getPartitionData(roomId, partition);

                                if (partitionData) {
                                    // Archive to Cloud Storage
                                    await archivePartition(roomId, partition, partitionData);
                                    archivedCount++;
                                    logger.info(`Archived partition: ${roomId}/${partition}`);
                                }

                                // Delete from RTDB
                                await rtdb.ref(`chat_rooms/${roomId}/messages/${partition}`).remove();
                                deletedCount++;
                                logger.info(`Deleted partition: ${roomId}/${partition}`);
                            } catch (err) {
                                logger.error(`Failed to process ${roomId}/${partition}`, err);
                            }
                        })()
                    );
                }
            });
        });

        await Promise.all(promises);

        logger.info(`Chat cleanup complete. Archived ${archivedCount} and deleted ${deletedCount} partitions.`);
        return {
            success: true,
            archivedPartitions: archivedCount,
            deletedPartitions: deletedCount,
            cutoffPartition: cutoffPartition,
            retentionDays: 30,
        };

    } catch (error) {
        logger.error("Chat cleanup failed", error);
        throw error;
    }
});

