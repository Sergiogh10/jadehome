CREATE TABLE `bookings` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`trip_id` char(36) NOT NULL,
	`type` enum('flight','hotel','car','train','ferry','activity','insurance','transfer') NOT NULL,
	`provider` varchar(120) NOT NULL,
	`locator_enc` varbinary(512),
	`starts_at` char(16),
	`ends_at` char(16),
	`from_place` varchar(80),
	`to_place` varchar(80),
	`cost_cents` bigint,
	`paid` boolean NOT NULL,
	`confirmed` boolean NOT NULL,
	`notes` varchar(500),
	CONSTRAINT `bookings_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `entity_links` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`from_entity` varchar(40) NOT NULL,
	`from_id` char(36) NOT NULL,
	`to_entity` varchar(40) NOT NULL,
	`to_id` char(36) NOT NULL,
	`relation` enum('expense_of','document_of','task_of','product_of','related') NOT NULL,
	CONSTRAINT `entity_links_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `itinerary_items` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`trip_id` char(36) NOT NULL,
	`date` date NOT NULL,
	`time` char(5),
	`title` varchar(120) NOT NULL,
	`kind` enum('activity','transfer','meal','free') NOT NULL,
	`location_name` varchar(120),
	`notes` varchar(500),
	`position` int NOT NULL,
	CONSTRAINT `itinerary_items_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `packing_items` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`trip_id` char(36) NOT NULL,
	`name` varchar(120) NOT NULL,
	`assignee_id` char(36),
	`packed` boolean NOT NULL,
	CONSTRAINT `packing_items_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `trip_experiences` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`trip_id` char(36) NOT NULL,
	`title` varchar(120) NOT NULL,
	`achievement_key` varchar(60),
	`done` boolean NOT NULL,
	CONSTRAINT `trip_experiences_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `trips` (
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
	`status` enum('idea','planning','booked','ongoing','done') NOT NULL,
	`start_date` date,
	`end_date` date,
	`budget_cents` bigint,
	`participant_ids` json NOT NULL,
	`country_codes` json NOT NULL,
	`notes` varchar(1000),
	CONSTRAINT `trips_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `bookings_family_seq` ON `bookings` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `links_family_seq` ON `entity_links` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `itinerary_family_seq` ON `itinerary_items` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `packing_family_seq` ON `packing_items` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `experiences_family_seq` ON `trip_experiences` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `trips_family_seq` ON `trips` (`family_id`,`server_seq`);