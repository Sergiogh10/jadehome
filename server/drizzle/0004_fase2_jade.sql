CREATE TABLE `pet_events` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`pet_id` char(36) NOT NULL,
	`type` enum('fed','medication','care','vaccine','deworming','vet_visit','weight','note') NOT NULL,
	`occurred_at` datetime(3) NOT NULL,
	`performed_by` char(36) NOT NULL,
	`value` decimal(6,2),
	`details` varchar(500),
	`next_due_on` date,
	CONSTRAINT `pet_events_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `pet_schedules` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`pet_id` char(36) NOT NULL,
	`type` enum('fed','medication','care','vaccine','deworming','vet_visit','weight','note') NOT NULL,
	`name` varchar(80) NOT NULL,
	`rrule` varchar(200) NOT NULL,
	`time_of_day` varchar(5),
	`dose` varchar(80),
	`active` boolean NOT NULL DEFAULT true,
	CONSTRAINT `pet_schedules_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `pets` (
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
	`species` enum('cat','dog','other') NOT NULL,
	`breed` varchar(80),
	`sex` enum('female','male','unknown') NOT NULL DEFAULT 'unknown',
	`birth_date` date,
	`food_notes` varchar(500),
	`notes` varchar(1000),
	CONSTRAINT `pets_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `pet_events_family_seq` ON `pet_events` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `pet_events_pet_type` ON `pet_events` (`pet_id`,`type`,`occurred_at`);--> statement-breakpoint
CREATE INDEX `pet_schedules_family_seq` ON `pet_schedules` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `pets_family_seq` ON `pets` (`family_id`,`server_seq`);