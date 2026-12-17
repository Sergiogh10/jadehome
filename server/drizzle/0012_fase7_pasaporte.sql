CREATE TABLE `achievement_unlocks` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`achievement_key` varchar(60) NOT NULL,
	`unlocked_on` date NOT NULL,
	`confirmed_by` json NOT NULL,
	CONSTRAINT `achievement_unlocks_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `country_visits` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`country_code` varchar(6) NOT NULL,
	`user_ids` json NOT NULL,
	`first_visit_on` date,
	`source` enum('trip','manual') NOT NULL,
	CONSTRAINT `country_visits_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `dream_destination_prefs` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`destination_id` char(36) NOT NULL,
	`interest` enum('love','like','maybe') NOT NULL,
	CONSTRAINT `dream_destination_prefs_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `dream_destinations` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`country_code` varchar(6) NOT NULL,
	`region` varchar(120),
	`priority` enum('low','medium','high') NOT NULL,
	`seasons` json NOT NULL,
	`budget_cents` bigint,
	`notes` varchar(1000),
	CONSTRAINT `dream_destinations_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `patches` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`country_code` varchar(6) NOT NULL,
	`physical_status` enum('have','pending') NOT NULL,
	`obtained_on` date,
	`notes` varchar(500),
	CONSTRAINT `patches_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `achievement_family_seq` ON `achievement_unlocks` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `country_visits_family_seq` ON `country_visits` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `dream_prefs_family_seq` ON `dream_destination_prefs` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `dream_dest_family_seq` ON `dream_destinations` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `patches_family_seq` ON `patches` (`family_id`,`server_seq`);