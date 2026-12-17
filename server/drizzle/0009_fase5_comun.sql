CREATE TABLE `fam_contributions` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`amount_cents` bigint NOT NULL,
	`date` date NOT NULL,
	`to_account_id` char(36) NOT NULL,
	`notes` varchar(500),
	CONSTRAINT `fam_contributions_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fam_insurances` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`type` enum('home','life','car','health','pet','travel','other') NOT NULL,
	`provider` varchar(80) NOT NULL,
	`premium_cents` bigint NOT NULL,
	`billing_cycle` enum('monthly','bimonthly','quarterly','yearly') NOT NULL,
	`renewal_date` date,
	`coverage_notes` varchar(1000),
	CONSTRAINT `fam_insurances_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fam_liabilities_meta` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`account_id` char(36) NOT NULL,
	`principal_cents` bigint NOT NULL,
	`interest_rate_bp` int NOT NULL,
	`term_months` int NOT NULL,
	`start_date` date NOT NULL,
	`monthly_payment_cents` bigint NOT NULL,
	`lender` varchar(80),
	CONSTRAINT `fam_liabilities_meta_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `fam_utilities` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`type` enum('electricity','water','gas','internet','phone','community','other') NOT NULL,
	`provider` varchar(80) NOT NULL,
	`avg_amount_cents` bigint NOT NULL,
	`billing_cycle` enum('monthly','bimonthly','quarterly','yearly') NOT NULL,
	CONSTRAINT `fam_utilities_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `fam_contrib_family_seq` ON `fam_contributions` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fam_insurances_family_seq` ON `fam_insurances` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fam_liab_family_seq` ON `fam_liabilities_meta` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `fam_utilities_family_seq` ON `fam_utilities` (`family_id`,`server_seq`);