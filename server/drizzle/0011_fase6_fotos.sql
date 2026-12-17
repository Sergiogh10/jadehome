CREATE TABLE `attachments` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`scope` enum('personal','family') NOT NULL,
	`mime` varchar(60) NOT NULL,
	`size_bytes` int NOT NULL,
	`storage_key` varchar(120) NOT NULL,
	`created_at` datetime(3) NOT NULL,
	CONSTRAINT `attachments_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `wish_images` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`wish_id` char(36) NOT NULL,
	`attachment_id` char(36) NOT NULL,
	`position` int NOT NULL,
	CONSTRAINT `wish_images_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `attachments_family` ON `attachments` (`family_id`);--> statement-breakpoint
CREATE INDEX `wish_images_family_seq` ON `wish_images` (`family_id`,`server_seq`);