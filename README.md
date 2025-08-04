# Restate 1.2 Announcement Demos: Distributed Restate

This repository contains two demos showcasing distributed deployments with Restate. 
The first one demonstrates high availability, and the second one shows how to scale up from a single node to a cluster, and reconfigure clusters on the fly.

## Prerequisites
You need the following tools installed:
- Node.js and npm to run the TypeScript services used in this demo. 
- Docker and Docker Compose to run the Restate cluster.

## Demo 1: High Availability Demo

This demo shows how Restate can handle node failures and still be available for writes.
It also shows how the cluster recovers when the nodes are brought back up, maintaining consistency at all times.
Finally, it shows how the cluster stalls when there are not enough nodes available to maintain the replication factor.

### Pre-demo setup

Install the npm dependencies and start the service:
```shell
npm install && npm run dev
```

Go to the folder with the docker compose file for this demo and start the Restate cluster:
```shell
cd availability-demo
docker compose up
```

Register the service
```shell
restate deployments register http://host.docker.internal:9080
```
You can also do this via the UI at http://localhost:9070, if you don't have the CLI installed.

Start the three counter clients in three different terminal windows, to start sending requests:
```shell
npm run client
```
This client will try sending requests to node1 by default. If this node is down, it tries node2, and then node3.

```shell
npm run client2
```
This client will try sending requests to node2 by default. If this node is down, it tries node3, and then node1.
```shell
npm run client3
```
This client will try sending requests to node3 by default. If this node is down, it tries node1, and then node2.

**Note:** in a real-world scenario, you would have a load balancer in front of the nodes, and the clients would be configured to send requests to the load balancer.
For the sake of the demo, to show clearly which node is down, we are using the clients to send requests to specific nodes.

### Demo
Check the partitioning and leaders per partition:

```shell
docker compose exec node1 restatectl status
```
You can use `restatectl status` if you have `restatectl` installed locally.

Have a look at a partition that has node3 as the leader. 
We will now kill this node and see how the leader changes. 
The cluster maintains write availability, since the replication factor is 2, and there are still two nodes available.

```shell
docker compose kill node3
```

Check how the leaders changed for the partitions that before had node3 as leader:

```shell
docker compose exec node1 restatectl status
```

Restart the node:
```shell
docker compose restart node3
```

You will see that the node becomes available again and gets added to the cluster. 

Now kill two nodes and to see how the cluster stalls when we lose write availability (# nodes < replication factor):

```shell
docker compose kill node2
docker compose kill node3
```

Bring back the nodes, and see how the cluster recovers and starts processing again:

```shell
docker compose restart node2
docker compose restart node3
```

## Demo 2: Scale up from one node to a cluster

This demo shows how to scale up a Restate deployment from a single node to a cluster, and how to reconfigure the cluster on the fly.

### Pre-demo setup

Install the npm dependencies and start the service:
```shell
npm install && npm run app-dev
```

Go to the folder with the docker compose file for this demo and start the first node of the Restate cluster:

```shell
cd scale-demo
docker compose up -d node1
```

Register the service
```shell
restate deployments register http://host.docker.internal:9080
```
You can also do this via the UI at http://localhost:9070, if you don't have the CLI installed.

Start the counter client in a different terminal window, to start sending requests:
```shell
npm run client
```

### Demo

Show the status:
```shell
docker compose exec node1 restatectl status
```
You can use `restatectl status` if you have `restatectl` installed locally.

Spin up the other nodes:

```shell
docker compose up -d node2
```

```shell
docker compose up -d node3
```

Reconfigure the cluster to have log replication set to 2:
```shell
docker compose exec node1 restatectl config set --log-replication 2
```

Show that these new nodes joined the cluster:
```shell
docker compose exec node1 restatectl status
```
Rerun until applied-lsn is the same, or 1 less, for all nodes.


Then kill node1:
```shell
docker compose kill node1
```

Show that the cluster is still available and that the leaders have changed:
```shell
docker compose exec node2 restatectl status
```
Note that this command is pointed at node2, since node1 is down.


## Drain a region and reconfigure the cluster

```shell
docker compose rm 
docker compose up
```

First, we start the Restate Server. We start three nodes in three different regions.
The cluster is set up to replicate to two regions and two zones.

```shell
restate-server --config-file node1.toml
restate-server --config-file node2.toml
restate-server --config-file node3.toml
restate-server --config-file node4.toml
restate-server --config-file node5.toml
restate-server --config-file node6.toml
```

You can see all the nodes and their regions here: 

```shell
restatectl status
```

I have the counter service already running. Let me register the service:

```shell
restate dp reg localhost:9080
```


Now I will start the clients:

```shell
npm run client
npm run client2
npm run client3
npm run client4
npm run client5
npm run client6
```

Every client will be sending requests to a different node.
So client 1 will increment counter 1, and will send requests to node 1.
Client 2 increments counter 2 and sends requests to node 2, and client 3 increments counter 3 on node 3.

And when we migrate the nodes away from a region, we will see that the counters always stay correct. And monotonically increasing.

# Draining a region

I will give a quick demo of draining a region and moving the partition processors to another region.

Here I have a cluster with six nodes running. 
And here I have 6 clients running, each sending requests to increment a different counter to a different node.

So client 1 will increment counter 1, and will send requests to node 1.
Client 2 increments counter 2 and sends requests to node 2, and client 3 increments counter 3 on node 3.



First show:
```shell
restatectl node list --extra
```

Let's list the metadata servers.
Here we see that all nodes are part of the members, so participating in consensus.
```shell
restatectl metadata-server ls
```

```shell
restatectl partitions ls
```

First, we reconfigure the metadata store cluster to remove nodes from region `us-east-2`.

```
restatectl metadata-server remove-node N4,N5,N6
```

The metadata is now exclusively hosted in region `us-east-1` . Any regional `us-east-1` outage will cause metadata unavailability.

Then we mark the log-servers in region `us-east-2` as read-only to exclude them from being used for new node sets

```
restatectl node set-storage-state --force --nodes N4,N5,N6 --storage-state read-only
```

Then we mark the workers in region `us-east-2` as draining.
This encourages the system to move partition processors to other nodes.

```
restatectl node set-worker-state --force --nodes N4,N5,N6 --worker-state draining
```

When this is done, we need to reconfigure the cluster replication to no longer require `{region: 2}` replication

```
restatectl config set --replication '{zone: 2}'
```

- This will move all partition processors (including the leaders) to region `us-east-1`.
- Moving partition processors over can take a bit of time because they might need to download the snapshot and catch up.
- Moving the partition processor leaders to region `us-east-1` will reconfigure the logs with the new replication property.


And now if we do restatectl status, we should see that the nodes from region `us-east-2` are no longer part of the cluster.

```shell
restatectl node list --extra
```

And we also see that the counters kept updating.

So we drained region `us-east-2` and moved all the partition processors to region `us-east-1`.


```shell
restatectl partitions ls
```



# Optional
Now, we would have to trigger snapshots and trim the old loglets.
We need to do that to ensure that we no longer depend on historical node sets from region `us-east-2`.
And to ensure that we can tolerate a single AZ outage after the hand-over.

```
./create-snapshots.sh
```

Now we can remove the node from region `us-east-1` from the cluster.

```
restatectl node remove --nodes N4,N5,N6
```
