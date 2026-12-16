CREATE TABLE `fin_budgets` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`period` enum('monthly','yearly') NOT NULL,
	`category_id` char(36) NOT NULL,
	`amount_cents` bigint NOT NULL,
	`starts_on` date NOT NULL,
	`rollover` boolean NOT NULL DEFAULT false,
	CONSTRAINT `fin_budgets_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fin_goal_contributions` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`goal_id` char(36) NOT NULL,
	`amount_cents` bigint NOT NULL,
	`date` date NOT NULL,
	`transaction_id` char(36),
	CONSTRAINT `fin_goal_contributions_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fin_goals` (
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
	`target_cents` bigint NOT NULL,
	`target_date` date,
	`icon` varchar(40) NOT NULL,
	`color` varchar(16) NOT NULL,
	`linked_account_id` char(36),
	`status` enum('active','achieved','archived') NOT NULL DEFAULT 'active',
	`achieved_at` datetime(3),
	CONSTRAINT `fin_goals_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fin_recurring_rules` (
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
	`type` enum('income','expense','transfer') NOT NULL,
	`amount_cents` bigint NOT NULL,
	`category_id` char(36),
	`transfer_account_id` char(36),
	`description` varchar(160),
	`rrule` varchar(200) NOT NULL,
	`next_date` date NOT NULL,
	`auto_create` boolean NOT NULL DEFAULT false,
	`end_date` date,
	CONSTRAINT `fin_recurring_rules_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `fin_budgets_family_seq` ON `fin_budgets` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_budgets_owner_scope` ON `fin_budgets` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `fin_goal_contrib_family_seq` ON `fin_goal_contributions` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_goal_contrib_owner_scope` ON `fin_goal_contributions` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `fin_goals_family_seq` ON `fin_goals` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_goals_owner_scope` ON `fin_goals` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `fin_rules_family_seq` ON `fin_recurring_rules` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_rules_owner_scope` ON `fin_recurring_rules` (`owner_id`,`scope`);