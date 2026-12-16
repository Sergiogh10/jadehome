CREATE TABLE `rooms` (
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
	`type` enum('living','kitchen','bedroom','bathroom','terrace','office','garage','storage','general','custom') NOT NULL,
	CONSTRAINT `rooms_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `task_completions` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`task_id` char(36) NOT NULL,
	`task_title` varchar(160) NOT NULL,
	`completed_by` char(36) NOT NULL,
	`completed_at` datetime(3) NOT NULL,
	CONSTRAINT `task_completions_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `task_lists` (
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
	`icon` varchar(40) NOT NULL,
	CONSTRAINT `task_lists_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE TABLE `tasks` (
	`id` char(36) NOT NULL,
	`family_id` char(36) NOT NULL,
	`owner_id` char(36) NOT NULL,
	`version` int NOT NULL DEFAULT 1,
	`server_seq` bigint NOT NULL,
	`created_at` datetime(3) NOT NULL,
	`updated_at` datetime(3) NOT NULL,
	`deleted_at` datetime(3),
	`scope` enum('personal','family') NOT NULL,
	`list_id` char(36),
	`parent_id` char(36),
	`title` varchar(160) NOT NULL,
	`notes` varchar(1000),
	`assignment` enum('unassigned','assigned','shared','rotating') NOT NULL DEFAULT 'unassigned',
	`assignee_id` char(36),
	`rotation` json,
	`priority` enum('none','low','medium','high') NOT NULL DEFAULT 'none',
	`due_date` date,
	`due_time` varchar(5),
	`rrule` varchar(200),
	`room_id` char(36),
	`completed_at` datetime(3),
	`completed_by` char(36),
	CONSTRAINT `tasks_id` PRIMARY KEY(`id`)
);
--> statement-breakpoint
CREATE INDEX `rooms_family_seq` ON `rooms` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `task_completions_family_seq` ON `task_completions` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `task_completions_task` ON `task_completions` (`task_id`);--> statement-breakpoint
CREATE INDEX `task_lists_family_seq` ON `task_lists` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `task_lists_owner_scope` ON `task_lists` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `tasks_family_seq` ON `tasks` (`family_id`,`server_seq`);--> statement-breakpoint
CREATE INDEX `tasks_owner_scope` ON `tasks` (`owner_id`,`scope`);--> statement-breakpoint
CREATE INDEX `tasks_due` ON `tasks` (`family_id`,`due_date`);