CREATE TABLE `fin_accounts` (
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
	`type` enum('checking','cash','savings','investment','fund','deposit','loan','debt','other_asset') NOT NULL,
	`institution` varchar(80),
	`opening_balance_cents` bigint NOT NULL,
	`is_liability` boolean NOT NULL DEFAULT false,
	`include_in_net_worth` boolean NOT NULL DEFAULT true,
	`archived` boolean NOT NULL DEFAULT false,
	`color` varchar(16) NOT NULL,
	`icon` varchar(40) NOT NULL,
	CONSTRAINT `fin_accounts_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fin_categories` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`name` varchar(60) NOT NULL,
	`parent_id` char(36),
	`kind` enum('income','expense') NOT NULL,
	`color` varchar(16) NOT NULL,
	`icon` varchar(40) NOT NULL,
	`is_system` boolean NOT NULL DEFAULT false,
	CONSTRAINT `fin_categories_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fin_transactions` (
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
	`type` enum('income','expense','transfer','adjustment','family_contribution') NOT NULL,
	`amount_cents` bigint NOT NULL,
	`adjustment_sign` enum('plus','minus'),
	`date` date NOT NULL,
	`category_id` char(36),
	`description` varchar(160),
	`notes` varchar(1000),
	`transfer_account_id` char(36),
	`recurring_rule_id` char(36),
	`family_contribution_id` char(36),
	`is_pending` boolean NOT NULL DEFAULT false,
	CONSTRAINT `fin_transactions_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `fin_accounts_family_seq` ON `fin_accounts` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_accounts_owner_scope` ON `fin_accounts` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `fin_categories_family_seq` ON `fin_categories` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_categories_owner_scope` ON `fin_categories` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `fin_tx_family_seq` ON `fin_transactions` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fin_tx_owner_scope` ON `fin_transactions` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `fin_tx_account_date` ON `fin_transactions` (`account_id`,`date`);