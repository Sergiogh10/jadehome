CREATE TABLE `meal_plan_entries` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`date` date NOT NULL,
	`slot_id` char(36) NOT NULL,
	`recipe_id` char(36),
	`free_text` varchar(160),
	`servings` int NOT NULL,
	`cooked_at` datetime(3),
	CONSTRAINT `meal_plan_entries_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `meal_slots` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`name` varchar(40) NOT NULL,
	`position` int NOT NULL DEFAULT 0,
	`enabled` boolean NOT NULL DEFAULT true,
	CONSTRAINT `meal_slots_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `recipe_ingredients` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`recipe_id` char(36) NOT NULL,
	`product_id` char(36),
	`name` varchar(120) NOT NULL,
	`quantity` decimal(12,3),
	`unit` varchar(16),
	`optional` boolean NOT NULL DEFAULT false,
	`position` int NOT NULL DEFAULT 0,
	CONSTRAINT `recipe_ingredients_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `recipe_steps` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL DEFAULT 'family',
	`recipe_id` char(36) NOT NULL,
	`position` int NOT NULL DEFAULT 0,
	`text` varchar(1000) NOT NULL,
	`timer_seconds` int,
	CONSTRAINT `recipe_steps_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `recipes` (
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
	`servings` int NOT NULL,
	`prep_minutes` int,
	`cook_minutes` int,
	`difficulty` enum('easy','medium','hard') NOT NULL DEFAULT 'easy',
	`categories` json,
	`source` varchar(160),
	`rating` int,
	`is_favorite` boolean NOT NULL DEFAULT false,
	CONSTRAINT `recipes_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `meal_plan_family_seq` ON `meal_plan_entries` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `meal_plan_date` ON `meal_plan_entries` (`family_id`,`date`);--> statement-breakpoint
CREATE INDEX `meal_slots_family_seq` ON `meal_slots` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `recipe_ingredients_family_seq` ON `recipe_ingredients` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `recipe_ingredients_recipe` ON `recipe_ingredients` (`recipe_id`);--> statement-breakpoint
CREATE INDEX `recipe_steps_family_seq` ON `recipe_steps` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `recipe_steps_recipe` ON `recipe_steps` (`recipe_id`);--> statement-breakpoint
CREATE INDEX `recipes_family_seq` ON `recipes` (`family_id`,`server_seq`);