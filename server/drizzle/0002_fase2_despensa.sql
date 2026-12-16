CREATE TABLE `pantry_items` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`product_id` char(36) NOT NULL,
	`location_id` char(36) NOT NULL,
	`quantity` decimal(12,3),
	`level` enum('available','low','out'),
	`unit` varchar(16),
	`purchased_on` date,
	`expires_on` date,
	CONSTRAINT `pantry_items_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `pantry_locations` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`name` varchar(60) NOT NULL,
	`icon` varchar(40) NOT NULL,
	`position` int NOT NULL DEFAULT 0,
	CONSTRAINT `pantry_locations_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `pantry_movements` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`pantry_item_id` char(36) NOT NULL,
	`delta` decimal(12,3) NOT NULL,
	`reason` enum('purchase','consumed','cooked','expired','correction') NOT NULL,
	`ref_entity` varchar(40),
	`ref_id` char(36),
	CONSTRAINT `pantry_movements_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `purchases` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`list_id` char(36),
	`store_id` char(36),
	`date` date NOT NULL,
	`total_cents` bigint NOT NULL,
	`item_count` int NOT NULL DEFAULT 0,
	CONSTRAINT `purchases_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `pantry_items_family_seq` ON `pantry_items` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `pantry_items_expires` ON `pantry_items` (`family_id`,`expires_on`);--> statement-breakpoint
CREATE INDEX `pantry_items_product` ON `pantry_items` (`family_id`,`product_id`);--> statement-breakpoint
CREATE INDEX `pantry_locations_family_seq` ON `pantry_locations` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `pantry_movements_family_seq` ON `pantry_movements` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `pantry_movements_item` ON `pantry_movements` (`pantry_item_id`);--> statement-breakpoint
CREATE INDEX `purchases_family_seq` ON `purchases` (`family_id`,`server_seq`);