CREATE TABLE `fin_valuations` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`account_id` char(36) NOT NULL,
	`date` date NOT NULL,
	`value_cents` bigint NOT NULL,
	CONSTRAINT `fin_valuations_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `subscription_price_history` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`subscription_id` char(36) NOT NULL,
	`amount_cents` bigint NOT NULL,
	`effective_from` date NOT NULL,
	CONSTRAINT `subscription_price_history_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `subscriptions` (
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
	`amount_cents` bigint NOT NULL,
	`billing_cycle` enum('weekly','monthly','quarterly','yearly') NOT NULL,
	`next_renewal` date NOT NULL,
	`payment_account_id` char(36),
	`payment_method_label` varchar(80),
	`category_id` char(36),
	`status` enum('active','trial','paused','cancelled') NOT NULL,
	`trial_ends_on` date,
	`manage_url` varchar(300),
	`remind_days_before` int NOT NULL DEFAULT 3,
	`notes` varchar(500),
	CONSTRAINT `subscriptions_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `fin_valuations_family_seq` ON `fin_valuations` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_valuations_owner_scope` ON `fin_valuations` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `sub_price_family_seq` ON `subscription_price_history` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `sub_price_owner_scope` ON `subscription_price_history` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `subscriptions_family_seq` ON `subscriptions` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `subscriptions_owner_scope` ON `subscriptions` (`owner_id`,`scope`);