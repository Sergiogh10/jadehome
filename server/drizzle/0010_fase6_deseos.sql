CREATE TABLE `gift_reservations` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'personal',
	`wish_id` char(36) NOT NULL,
	`status` enum('reserved','bought','wrapped','delivered') NOT NULL,
	`real_price_cents` bigint,
	`bought_on` date,
	`deliver_on` date,
	`private_notes` varchar(1000),
	`occasion` enum('birthday','anniversary','christmas','just_because','other') NOT NULL,
	CONSTRAINT `gift_reservations_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `plan_collection_items` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`collection_id` char(36) NOT NULL,
	`plan_id` char(36) NOT NULL,
	CONSTRAINT `plan_collection_items_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `plan_collections` (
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
	`icon` varchar(40) NOT NULL,
	CONSTRAINT `plan_collections_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `plan_favorites` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`plan_id` char(36) NOT NULL,
	CONSTRAINT `plan_favorites_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `plans` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`title` varchar(120) NOT NULL,
	`category` enum('restaurants','food','cinema','series','culture','nature','adventure','sport','diving','getaway','wellness','experience','at_home') NOT NULL,
	`description` varchar(1000),
	`location_name` varchar(120),
	`url` varchar(500),
	`budget_cents` bigint,
	`duration_minutes` int,
	`seasons` json NOT NULL,
	`status` enum('pending','done') NOT NULL DEFAULT 'pending',
	`done_on` date,
	`rating` int,
	CONSTRAINT `plans_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `wishes` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`type` enum('product','experience') NOT NULL,
	`name` varchar(120) NOT NULL,
	`url` varchar(500),
	`approx_price_cents` bigint,
	`size` varchar(40),
	`color` varchar(40),
	`variant` varchar(80),
	`category` varchar(40),
	`priority` enum('low','medium','high') NOT NULL,
	`description` varchar(1000),
	`added_on` date NOT NULL,
	`obtained` boolean NOT NULL DEFAULT false,
	CONSTRAINT `wishes_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `gift_res_owner_seq` ON `gift_reservations` (`owner_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `gift_res_family_seq` ON `gift_reservations` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `plan_coll_items_family_seq` ON `plan_collection_items` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `plan_coll_family_seq` ON `plan_collections` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `plan_fav_family_seq` ON `plan_favorites` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `plans_family_seq` ON `plans` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `wishes_family_seq` ON `wishes` (`family_id`,`server_seq`);