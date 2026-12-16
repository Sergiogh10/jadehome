CREATE TABLE `products` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`name` varchar(120) NOT NULL,
	`brand` varchar(80),
	`barcode` varchar(32),
	`category` varchar(40),
	`default_unit` varchar(16),
	`tracking` enum('exact','simple') NOT NULL DEFAULT 'simple',
	`min_quantity` decimal(12,3),
	`usual_price_cents` bigint,
	`default_location_id` char(36),
	`auto_restock` boolean NOT NULL DEFAULT false,
	CONSTRAINT `products_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `shopping_items` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`list_id` char(36) NOT NULL,
	`product_id` char(36),
	`name` varchar(120) NOT NULL,
	`quantity` decimal(12,3),
	`unit` varchar(16),
	`category` varchar(40),
	`notes` varchar(255),
	`price_cents` bigint,
	`checked_by` char(36),
	`checked_at` datetime(3),
	`position` int NOT NULL DEFAULT 0,
	CONSTRAINT `shopping_items_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `shopping_lists` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`name` varchar(80) NOT NULL,
	`store_id` char(36),
	`status` enum('active','archived') NOT NULL DEFAULT 'active',
	`archived_at` datetime(3),
	CONSTRAINT `shopping_lists_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `stores` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`name` varchar(80) NOT NULL,
	`color` varchar(16) NOT NULL,
	`category_order` json NOT NULL,
	CONSTRAINT `stores_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `products_family_seq` ON `products` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `products_barcode` ON `products` (`family_id`,`barcode`);--> statement-breakpoint
CREATE INDEX `shopping_items_family_seq` ON `shopping_items` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `shopping_items_list` ON `shopping_items` (`list_id`);--> statement-breakpoint
CREATE INDEX `shopping_lists_family_seq` ON `shopping_lists` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `stores_family_seq` ON `stores` (`family_id`,`server_seq`);