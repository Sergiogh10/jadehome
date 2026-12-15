CREATE TABLE `activity_events` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`actor_id` char(36) NOT NULL,
	`action` varchar(40) NOT NULL,
	`entity` varchar(40) NOT NULL,
	`entity_id` char(36) NOT NULL,
	`summary` varchar(255) NOT NULL,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
	CONSTRAINT `activity_events_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `families` (
	`id` char(36) NOT NULL,
	`name` varchar(120) NOT NULL,
	`created_by` char(36) NOT NULL,
	`created_at` datetime(3) NOT NULL,
	CONSTRAINT `families_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `family_members` (
	`family_id` char(36) NOT NULL,
	`user_id` char(36) NOT NULL,
	`role` enum('owner','member') NOT NULL,
	`color` varchar(9) NOT NULL,
	`joined_at` datetime(3) NOT NULL,
	CONSTRAINT `family_members_family_id_user_id_pk` PRIMARY KEY(`family_id`,`user_id`)
);
--> statement-breakpoint
CREATE TABLE `invitations` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`created_by` char(36) NOT NULL,
	`code_hash` char(64) NOT NULL,
	`expires_at` datetime(3) NOT NULL,
	`used_by` char(36),
	`used_at` datetime(3),
	CONSTRAINT `invitations_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `refresh_tokens` (
	`id` char(36) NOT NULL,
	`session_id` char(36) NOT NULL,
	`user_id` char(36) NOT NULL,
	`device_name` varchar(80) NOT NULL,
	`token_hash` char(64) NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`expires_at` datetime(3) NOT NULL,
	`revoked_at` datetime(3),
	`last_used_at` datetime(3) NOT NULL,
	CONSTRAINT `refresh_tokens_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `sync_revocations` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`user_id` char(36) NOT NULL,
	`entity` varchar(40) NOT NULL,
	`entity_id` char(36) NOT NULL,
	`server_seq` bigint NOT NULL,
	CONSTRAINT `sync_revocations_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `sync_sequence` (
	`seq` bigint AUTO_INCREMENT NOT NULL,
	CONSTRAINT `sync_sequence_seq` PRIMARY KEY(`seq`)
);
--> statement-breakpoint
CREATE TABLE `tags` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`name` varchar(80) NOT NULL,
	`color` varchar(16) NOT NULL,
	CONSTRAINT `tags_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `users` (
	`id` char(36) NOT NULL,
	`email` varchar(254) NOT NULL,
	`password_hash` varchar(255) NOT NULL,
	`recovery_code_hash` varchar(255),
	`display_name` varchar(60) NOT NULL,
	`birthday` date,
	`failed_logins` int NOT NULL DEFAULT 0,
	`locked_until` datetime(3),
	`created_at` datetime(3) NOT NULL,
	CONSTRAINT `users_id` PRIMARY KEY(`id`),
	CONSTRAINT `users_email_unique` UNIQUE(`email`)
);
--> statement-breakpoint
CREATE INDEX `activity_family_seq` ON `activity_events` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `family_members_user` ON `family_members` (`user_id`);--> statement-breakpoint
CREATE INDEX `invitations_code` ON `invitations` (`code_hash`);--> statement-breakpoint
CREATE INDEX `refresh_tokens_hash` ON `refresh_tokens` (`token_hash`);--> statement-breakpoint
CREATE INDEX `refresh_tokens_user` ON `refresh_tokens` (`user_id`);--> statement-breakpoint
CREATE INDEX `refresh_tokens_session` ON `refresh_tokens` (`session_id`);--> statement-breakpoint
CREATE INDEX `sync_revocations_user_seq` ON `sync_revocations` (`user_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `tags_family_seq` ON `tags` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `tags_owner_scope` ON `tags` (`owner_id`,`scope`);